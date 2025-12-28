import socket from '@ohos.net.socket';
import hilog from '@ohos.hilog';
import type { BusinessError } from '@ohos.base';

import { LineAccumulator, arrayBufferToAsciiString } from './BufferUtils';
import type {
  CmdMessage,
  CmdResultMessage,
  ControlInboundMessage,
  HelloAckMessage,
  HelloMessage,
  ListAppsCmdMessage,
  OpenMessage,
  PingMessage,
  InputTextCmdMessage,
  KeyEventCmdMessage,
  StartAppCmdMessage,
  SwipeCmdMessage,
  TapCmdMessage
} from './TunnelProtocol';
import { TunnelChannel } from './TunnelChannel';

const DOMAIN = 0x3200;
const TAG = 'LocalHdcTunnel';

interface PendingCmdEntry {
  resolve: (r: CmdResultMessage) => void;
  reject: (e: Error) => void;
  timer: number;
}

function sendText(tcp: socket.TCPSocket, text: string): void {
  const opts: socket.TCPSendOptions = { data: text, encoding: 'utf-8' } as socket.TCPSendOptions;
  tcp.send(opts, () => {});
}

function connectTcp(host: string, port: number, timeoutMs: number): Promise<socket.TCPSocket> {
  const tcp = socket.constructTCPSocketInstance();
  const address: socket.NetAddress = { address: host, port, family: 1 } as socket.NetAddress;
  const options: socket.TCPConnectOptions = { address, timeout: timeoutMs } as socket.TCPConnectOptions;
  return new Promise((resolve, reject) => {
    tcp.connect(options, (err) => {
      if (err) {
        try {
          tcp.close();
        } catch (_) {
          // ignore
        }
        reject(new Error(`connect failed ${host}:${port} err=${JSON.stringify(err)}`));
      } else {
        resolve(tcp);
      }
    });
  });
}

export interface TunnelStatus {
  connected: boolean;
  deviceId: string;
  forwardHost: string;
  forwardPort: number;
}

export class TunnelClient {
  private serverHost: string = '';
  private controlPort: number = 0;
  private localHost: string = '127.0.0.1';
  private localPort: number = 0;
  private deviceId: string = 'device';

  private tcp: socket.TCPSocket | null = null;
  private token: string = '';
  private dataHost: string = '';
  private dataPort: number = 0;
  private forwardHost: string = '';
  private forwardPort: number = 0;

  private lineAcc: LineAccumulator = new LineAccumulator();
  private pingTimer: number | null = null;
  private reconnectTimer: number | null = null;
  private reconnectAttempt: number = 0;
  private autoReconnect: boolean = true;
  private starting: boolean = false;
  private cmdSeq: number = 0;
  private pendingCmds: Map<string, PendingCmdEntry> = new Map();
  private onLog: (line: string) => void;
  private onStatus: (s: TunnelStatus) => void;

  constructor(onLog: (line: string) => void, onStatus: (s: TunnelStatus) => void) {
    this.onLog = onLog;
    this.onStatus = onStatus;
  }

  setAutoReconnect(enabled: boolean): void {
    this.autoReconnect = enabled;
    if (!enabled && this.reconnectTimer !== null) {
      clearTimeout(this.reconnectTimer);
      this.reconnectTimer = null;
    }
  }

  configure(
    serverHost: string,
    controlPort: number,
    deviceId: string,
    localHost: string,
    localPort: number
  ): void {
    this.serverHost = serverHost.trim();
    this.controlPort = controlPort;
    this.deviceId = deviceId.trim();
    this.localHost = localHost.trim();
    this.localPort = localPort;
  }

  status(): TunnelStatus {
    return {
      connected: !!this.tcp && this.token.length > 0,
      deviceId: this.deviceId,
      forwardHost: this.forwardHost,
      forwardPort: this.forwardPort
    };
  }

  async start(): Promise<void> {
    if (this.tcp) {
      this.onLog('[tunnel] already started');
      return;
    }
    if (this.starting) {
      this.onLog('[tunnel] start already in progress');
      return;
    }
    if (!this.serverHost || this.controlPort <= 0 || this.localPort <= 0 || !this.deviceId) {
      this.onLog('[tunnel] invalid config (serverHost/controlPort/deviceId/localPort)');
      return;
    }

    if (this.reconnectTimer !== null) {
      clearTimeout(this.reconnectTimer);
      this.reconnectTimer = null;
    }

    this.starting = true;
    this.onLog(`[tunnel] connecting control ${this.serverHost}:${this.controlPort}...`);
    let tcp: socket.TCPSocket;
    try {
      tcp = await connectTcp(this.serverHost, this.controlPort, 6000);
    } catch (e) {
      this.onLog(`[tunnel] connect failed: ${String(e)}`);
      throw new Error(String(e));
    } finally {
      this.starting = false;
    }
    this.tcp = tcp;

    tcp.on('message', (info: socket.SocketMessageInfo) => {
      const chunk = arrayBufferToAsciiString(info.message);
      hilog.info(DOMAIN, TAG, 'control rx chunk bytes=%{public}d', info.message.byteLength);
      const lines = this.lineAcc.push(chunk);
      for (let i = 0; i < lines.length; i++) {
        this.handleControlLine(lines[i]);
      }
    });
    tcp.on('close', () => {
      void this.handleDisconnect('control closed');
    });
    tcp.on('error', (err: BusinessError) => {
      void this.handleDisconnect(`control error=${JSON.stringify(err)}`);
    });

    const hello: HelloMessage = {
      type: 'hello',
      deviceId: this.deviceId,
      localHost: this.localHost,
      localPort: this.localPort
    };
    sendText(tcp, `${JSON.stringify(hello)}\n`);
    this.onLog('[tunnel] hello sent');
    hilog.info(DOMAIN, TAG, 'control tx hello deviceId=%{public}s local=%{public}s:%{public}d', this.deviceId, this.localHost, this.localPort);

    this.pingTimer = setInterval(() => {
      if (!this.tcp) {
        return;
      }
      const ping: PingMessage = { type: 'ping', t: Date.now() };
      sendText(this.tcp, `${JSON.stringify(ping)}\n`);
    }, 15000);
  }

  async stop(reason: string): Promise<void> {
    if (this.pingTimer !== null) {
      clearInterval(this.pingTimer);
      this.pingTimer = null;
    }
    if (!this.tcp) {
      return;
    }
    this.onLog(`[tunnel] stopping: ${reason}`);
    const tcp = this.tcp;
    this.tcp = null;
    this.token = '';
    this.dataHost = '';
    this.dataPort = 0;
    this.forwardHost = '';
    this.forwardPort = 0;
    this.onStatus(this.status());

    const ids = Array.from(this.pendingCmds.keys());
    for (let i = 0; i < ids.length; i++) {
      const id = ids[i];
      const pending = this.pendingCmds.get(id);
      if (!pending) {
        continue;
      }
      clearTimeout(pending.timer);
      pending.reject(new Error(`tunnel stopped: ${reason} (cmdId=${id})`));
    }
    this.pendingCmds.clear();
    try {
      tcp.close();
    } catch (_) {
      // ignore
    }
  }

  async tap(x: number, y: number, timeoutMs: number = 8000): Promise<CmdResultMessage> {
    const msg: TapCmdMessage = { type: 'cmd', id: this.nextCmdId(), action: 'tap', x, y };
    return this.sendCmd(msg, timeoutMs);
  }

  async swipe(x1: number, y1: number, x2: number, y2: number, speed: number = 1000, timeoutMs: number = 12000): Promise<CmdResultMessage> {
    const msg: SwipeCmdMessage = { type: 'cmd', id: this.nextCmdId(), action: 'swipe', x1, y1, x2, y2, speed };
    return this.sendCmd(msg, timeoutMs);
  }

  async inputText(x: number, y: number, text: string, timeoutMs: number = 12000): Promise<CmdResultMessage> {
    const msg: InputTextCmdMessage = { type: 'cmd', id: this.nextCmdId(), action: 'inputText', x, y, text };
    return this.sendCmd(msg, timeoutMs);
  }

  async keyEvent(keyCode: number, timeoutMs: number = 8000): Promise<CmdResultMessage> {
    const msg: KeyEventCmdMessage = { type: 'cmd', id: this.nextCmdId(), action: 'keyEvent', keyCode };
    return this.sendCmd(msg, timeoutMs);
  }

  async listApps(includeSystemApps: boolean = false, timeoutMs: number = 20000): Promise<CmdResultMessage> {
    const msg: ListAppsCmdMessage = { type: 'cmd', id: this.nextCmdId(), action: 'listApps', includeSystemApps };
    return this.sendCmd(msg, timeoutMs);
  }

  async startApp(bundleName: string, abilityName: string, timeoutMs: number = 15000): Promise<CmdResultMessage> {
    const msg: StartAppCmdMessage = { type: 'cmd', id: this.nextCmdId(), action: 'startApp', bundleName, abilityName };
    return this.sendCmd(msg, timeoutMs);
  }

  private nextCmdId(): string {
    this.cmdSeq += 1;
    return `${Date.now()}-${this.cmdSeq}-${Math.floor(Math.random() * 1e9)}`;
  }

  private async sendCmd(msg: CmdMessage, timeoutMs: number): Promise<CmdResultMessage> {
    if (!this.tcp || !this.token) {
      throw new Error('tunnel not connected');
    }
    const id = msg.id;
    if (this.pendingCmds.has(id)) {
      throw new Error(`duplicate cmd id: ${id}`);
    }

    return new Promise<CmdResultMessage>((resolve: (r: CmdResultMessage) => void, reject: (e: Error) => void) => {
      const timer: number = setTimeout(() => {
        this.pendingCmds.delete(id);
        reject(new Error(`cmd timeout id=${id} action=${(msg as CmdMessage).action}`));
      }, timeoutMs);

      const pending: PendingCmdEntry = { resolve, reject, timer };
      this.pendingCmds.set(id, pending);
      sendText(this.tcp as socket.TCPSocket, `${JSON.stringify(msg)}\n`);
    });
  }

  private async handleDisconnect(reason: string): Promise<void> {
    await this.stop(reason);
    if (!this.autoReconnect) {
      return;
    }
    this.scheduleReconnect();
  }

  private scheduleReconnect(): void {
    if (this.reconnectTimer !== null) {
      return;
    }
    const cappedAttempt = Math.min(this.reconnectAttempt, 6);
    const delayMs = Math.min(30000, 1000 * Math.pow(2, cappedAttempt));
    this.onLog(`[tunnel] reconnect in ${delayMs}ms (attempt=${this.reconnectAttempt + 1})`);
    this.reconnectTimer = setTimeout(() => {
      this.reconnectTimer = null;
      this.reconnectAttempt += 1;
      void this.start().catch((e: Error) => {
        this.onLog(`[tunnel] reconnect start failed: ${String(e)}`);
        if (this.autoReconnect) {
          this.scheduleReconnect();
        }
      });
    }, delayMs);
  }

  private handleControlLine(line: string): void {
    try {
      hilog.info(DOMAIN, TAG, 'control rx line=%{public}s', line);
      const msg = JSON.parse(line) as ControlInboundMessage;
      if (msg.type === 'helloAck') {
        const ack = msg as HelloAckMessage;
        this.token = ack.token;
        this.dataHost = ack.dataHost;
        this.dataPort = ack.dataPort;
        this.forwardHost = ack.forwardHost;
        this.forwardPort = ack.forwardPort;
        this.reconnectAttempt = 0;
        this.onLog(`[tunnel] registered forward=${ack.forwardHost}:${ack.forwardPort} data=${ack.dataHost}:${ack.dataPort}`);
        hilog.info(DOMAIN, TAG, 'registered forward=%{public}s:%{public}d data=%{public}s:%{public}d',
          ack.forwardHost, ack.forwardPort, ack.dataHost, ack.dataPort);
        this.onStatus(this.status());
        return;
      }
      if (msg.type === 'open') {
        const open = msg as OpenMessage;
        this.onLog(`[tunnel] open channelId=${open.channelId}`);
        hilog.info(DOMAIN, TAG, 'open channelId=%{public}s', open.channelId);
        void this.handleOpen(open.channelId);
        return;
      }
      if (msg.type === 'pong') {
        return;
      }
      if (msg.type === 'cmdResult') {
        const r = msg as CmdResultMessage;
        const pending = this.pendingCmds.get(r.id);
        if (!pending) {
          this.onLog(`[tunnel] cmdResult without pending id=${r.id}`);
          return;
        }
        clearTimeout(pending.timer);
        this.pendingCmds.delete(r.id);
        pending.resolve(r);
        return;
      }
      hilog.warn(DOMAIN, TAG, 'unknown control msg: %{public}s', line);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'control line parse failed: %{public}s', `${line} err=${String(e)}`);
      this.onLog(`[tunnel] control parse failed: ${String(e)}`);
    }
  }

  private async handleOpen(channelId: string): Promise<void> {
    if (!this.token || !this.dataHost || this.dataPort <= 0) {
      this.onLog(`[tunnel] cannot open channel (not registered yet)`);
      hilog.warn(DOMAIN, TAG, 'cannot open channelId=%{public}s (not registered yet)', channelId);
      return;
    }
    try {
      const ch = new TunnelChannel(
        this.dataHost,
        this.dataPort,
        this.token,
        channelId,
        this.localHost,
        this.localPort,
        this.onLog
      );
      await ch.start();
      hilog.info(DOMAIN, TAG, 'channel started channelId=%{public}s', channelId);
    } catch (e) {
      this.onLog(`[tunnel] channel failed: ${String(e)}`);
      hilog.error(DOMAIN, TAG, 'channel failed channelId=%{public}s err=%{public}s', channelId, String(e));
    }
  }
}
