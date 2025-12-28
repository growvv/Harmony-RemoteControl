import socket from '@ohos.net.socket';
import type { BusinessError } from '@ohos.base';
import hilog from '@ohos.hilog';

import type { ChannelHelloMessage } from './TunnelProtocol';

const DOMAIN = 0x3200;
const TAG = 'LocalHdcTunnel';

function sendText(tcp: socket.TCPSocket, text: string): Promise<void> {
  const opts: socket.TCPSendOptions = { data: text, encoding: 'utf-8' } as socket.TCPSendOptions;
  return tcp.send(opts);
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

export class TunnelChannel {
  private readonly serverHost: string;
  private readonly serverPort: number;
  private readonly token: string;
  private readonly channelId: string;
  private readonly localHost: string;
  private readonly localPort: number;
  private readonly onLog: (line: string) => void;

  private serverSocket: socket.TCPSocket | null = null;
  private localSocket: socket.TCPSocket | null = null;
  private closed: boolean = false;

  constructor(
    serverHost: string,
    serverPort: number,
    token: string,
    channelId: string,
    localHost: string,
    localPort: number,
    onLog: (line: string) => void
  ) {
    this.serverHost = serverHost;
    this.serverPort = serverPort;
    this.token = token;
    this.channelId = channelId;
    this.localHost = localHost;
    this.localPort = localPort;
    this.onLog = onLog;
  }

  async start(): Promise<void> {
    this.onLog(`[channel ${this.channelId}] opening`);
    hilog.info(DOMAIN, TAG, 'channel opening id=%{public}s local=%{public}s:%{public}d data=%{public}s:%{public}d',
      this.channelId, this.localHost, this.localPort, this.serverHost, this.serverPort);
    const serverTcp = await connectTcp(this.serverHost, this.serverPort, 6000);
    const localTcp = await connectTcp(this.localHost, this.localPort, 6000);

    this.serverSocket = serverTcp;
    this.localSocket = localTcp;

    const hello: ChannelHelloMessage = { type: 'channel', token: this.token, channelId: this.channelId };
    await sendText(serverTcp, `${JSON.stringify(hello)}\n`);

    const forwardToLocal = (info: socket.SocketMessageInfo) => {
      if (this.closed || !this.localSocket) {
        return;
      }
      const opts: socket.TCPSendOptions = { data: info.message } as socket.TCPSendOptions;
      this.localSocket.send(opts, () => {});
    };
    const forwardToServer = (info: socket.SocketMessageInfo) => {
      if (this.closed || !this.serverSocket) {
        return;
      }
      const opts: socket.TCPSendOptions = { data: info.message } as socket.TCPSendOptions;
      this.serverSocket.send(opts, () => {});
    };

    const onClose = () => {
      void this.close('close');
    };
    const onErr = (err: BusinessError) => {
      void this.close(`error=${JSON.stringify(err)}`);
    };

    serverTcp.on('message', forwardToLocal);
    localTcp.on('message', forwardToServer);
    serverTcp.on('close', onClose);
    localTcp.on('close', onClose);
    serverTcp.on('error', onErr);
    localTcp.on('error', onErr);

    this.onLog(`[channel ${this.channelId}] connected; proxying bytes`);
    hilog.info(DOMAIN, TAG, 'channel connected id=%{public}s', this.channelId);
  }

  private async close(reason: string): Promise<void> {
    if (this.closed) {
      return;
    }
    this.closed = true;
    this.onLog(`[channel ${this.channelId}] closing (${reason})`);
    hilog.warn(DOMAIN, TAG, 'channel closing id=%{public}s reason=%{public}s', this.channelId, reason);

    const ss = this.serverSocket;
    const ls = this.localSocket;
    this.serverSocket = null;
    this.localSocket = null;

    try {
      ss?.close();
    } catch (_) {
      // ignore
    }
    try {
      ls?.close();
    } catch (_) {
      // ignore
    }
  }
}
