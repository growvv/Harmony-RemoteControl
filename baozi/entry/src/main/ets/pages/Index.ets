import type common from '@ohos.app.ability.common';
import type { CmdResultMessage } from '../tunnel/TunnelProtocol';
import { TunnelClient, TunnelStatus } from '../tunnel/TunnelClient';
import { BackgroundKeepAlive } from '../tunnel/BackgroundKeepAlive';

type ChatRole = 'user' | 'assistant';

interface ChatMessage {
  role: ChatRole;
  content: string;
  t: number;
}

@Entry
@Component
struct Index {
  @State serverHost: string = '192.168.31.50';
  @State controlPort: string = '19000';
  @State localHdcHost: string = '127.0.0.1';
  @State localHdcPort: string = '10190';
  @State deviceId: string = 'baozi-device-1';
  @State autoStart: boolean = true;

  @State statusText: string = 'disconnected';
  @State forwardText: string = '';

  @State chatInput: string = '';
  @State messages: ChatMessage[] = [];
  @State logs: string[] = [];

  private startedOnce: boolean = false;
  private bg: BackgroundKeepAlive = new BackgroundKeepAlive((line: string) => this.pushLog(line));
  private client: TunnelClient = new TunnelClient(
    (line: string) => this.pushLog(line),
    (s: TunnelStatus) => this.onStatus(s)
  );

  private pushLog(line: string): void {
    this.logs = [...this.logs, `${new Date().toISOString()} ${line}`].slice(-200);
  }

  private pushMsg(role: ChatRole, content: string): void {
    const msg: ChatMessage = { role, content, t: Date.now() };
    this.messages = [...this.messages, msg].slice(-100);
  }

  private onStatus(s: TunnelStatus): void {
    this.statusText = s.connected ? 'connected' : 'disconnected';
    this.forwardText = s.connected ? `${s.forwardHost}:${s.forwardPort}` : '';
  }

  private parseIntOr(raw: string, fallback: number): number {
    const n = Number.parseInt(raw, 10);
    if (Number.isFinite(n) && n > 0) {
      return n;
    }
    return fallback;
  }

  private async startTunnel(): Promise<void> {
    const cport = this.parseIntOr(this.controlPort, 19000);
    const lport = this.parseIntOr(this.localHdcPort, 10190);
    this.client.configure(this.serverHost, cport, this.deviceId, this.localHdcHost, lport);
    this.client.setAutoReconnect(true);
    try {
      const ctx = getContext(this);
      if (ctx) {
        await this.bg.start(ctx as common.UIAbilityContext);
      }
      await this.client.start();
      this.pushLog('[ui] start requested');
    } catch (e) {
      this.pushLog(`[ui] start failed: ${String(e)}`);
    }
  }

  private async stopTunnel(): Promise<void> {
    this.client.setAutoReconnect(false);
    const ctx = getContext(this);
    if (ctx) {
      await this.bg.stop(ctx as common.UIAbilityContext);
    }
    await this.client.stop('user');
    this.pushLog('[ui] stopped');
  }

  private async ensureConnected(): Promise<boolean> {
    const s = this.client.status();
    if (s.connected) {
      return true;
    }
    await this.startTunnel();
    return this.client.status().connected;
  }

  private async runCmd(name: string, fn: () => Promise<CmdResultMessage>): Promise<void> {
    try {
      const ok = await this.ensureConnected();
      if (!ok) {
        this.pushMsg('assistant', `未连接到 RemoteHdc（${this.serverHost}:${this.controlPort}），请先 Connect。`);
        return;
      }
      this.pushMsg('assistant', `执行：${name}`);
      const r = await fn();
      const tail = r.ok ? '成功' : `失败(exit=${r.exitCode})`;
      const stdout = (r.stdout || '').trim();
      const stderr = (r.stderr || '').trim();
      let details = `${tail}`;
      if (stdout) {
        details += `\nstdout:\n${stdout}`;
      }
      if (stderr) {
        details += `\nstderr:\n${stderr}`;
      }
      this.pushMsg('assistant', details);
    } catch (e) {
      this.pushMsg('assistant', `命令执行异常：${String(e)}`);
    }
  }

  private async handleUserText(text: string): Promise<void> {
    const t = text.trim();
    if (!t) {
      return;
    }

    // Basic rule-based "agent" for prototype; later replace with cloud model tool-calls.
    if (t === '/help' || t === 'help') {
      this.pushMsg('assistant', '支持指令：\n/tap x y\n/swipe x1 y1 x2 y2 [speed]\n/input x y text\n/home\n/back\n/listApps\n/startApp bundle ability');
      return;
    }

    if (t === '/home' || t.includes('主页') || t.toLowerCase() === 'home') {
      await this.runCmd('HOME', async () => this.client.keyEvent(1));
      return;
    }
    if (t === '/back' || t.includes('返回') || t.toLowerCase() === 'back') {
      await this.runCmd('BACK', async () => this.client.keyEvent(2));
      return;
    }
    if (t === '/listApps' || t.includes('应用列表') || t.includes('列出应用')) {
      await this.runCmd('listApps', async () => this.client.listApps(false));
      return;
    }
    if (t.includes('打开设置')) {
      await this.runCmd('startApp(com.huawei.settings/EntryAbility)', async () => this.client.startApp('com.huawei.settings', 'EntryAbility'));
      return;
    }

    const tapMatch = t.match(/^(?:\/tap|tap|点击)\s+(\d+)\s+(\d+)$/i);
    if (tapMatch) {
      const x = Number.parseInt(tapMatch[1], 10);
      const y = Number.parseInt(tapMatch[2], 10);
      await this.runCmd(`tap(${x},${y})`, async () => this.client.tap(x, y));
      return;
    }

    const swipeMatch = t.match(/^(?:\/swipe|swipe|滑动)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\d+)(?:\s+(\d+))?$/i);
    if (swipeMatch) {
      const x1 = Number.parseInt(swipeMatch[1], 10);
      const y1 = Number.parseInt(swipeMatch[2], 10);
      const x2 = Number.parseInt(swipeMatch[3], 10);
      const y2 = Number.parseInt(swipeMatch[4], 10);
      const speed = swipeMatch[5] ? Number.parseInt(swipeMatch[5], 10) : 1000;
      await this.runCmd(`swipe(${x1},${y1}→${x2},${y2},speed=${speed})`, async () => this.client.swipe(x1, y1, x2, y2, speed));
      return;
    }

    const inputMatch = t.match(/^(?:\/input|input|输入)\s+(\d+)\s+(\d+)\s+(.+)$/i);
    if (inputMatch) {
      const x = Number.parseInt(inputMatch[1], 10);
      const y = Number.parseInt(inputMatch[2], 10);
      const content = inputMatch[3];
      await this.runCmd(`inputText(${x},${y},len=${content.length})`, async () => this.client.inputText(x, y, content));
      return;
    }

    const startMatch = t.match(/^(?:\/startApp|startApp|启动)\s+([a-zA-Z0-9_.]+)\s+([a-zA-Z0-9_.]+)$/);
    if (startMatch) {
      const b = startMatch[1];
      const a = startMatch[2];
      await this.runCmd(`startApp(${b}/${a})`, async () => this.client.startApp(b, a));
      return;
    }

    this.pushMsg('assistant', '未识别指令。输入 /help 查看支持的最小指令集。');
  }

  aboutToAppear(): void {
    if (this.autoStart && !this.startedOnce) {
      this.startedOnce = true;
      void this.startTunnel();
    }
    if (this.messages.length === 0) {
      this.pushMsg('assistant', 'baozi 已启动。输入 /help 查看指令；或直接说“打开设置 / 返回 / 主页”。');
    }
  }

  build() {
    Column() {
      Text('baozi (AI assistant prototype)')
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .margin({ bottom: 6 });

      Text(`Tunnel: ${this.statusText}${this.forwardText ? `  forward=${this.forwardText}` : ''}`)
        .fontSize(12)
        .fontColor(Color.Gray)
        .margin({ bottom: 10 });

      Row() {
        Button('Connect').onClick(() => { void this.startTunnel(); });
        Button('Disconnect').margin({ left: 10 }).onClick(() => { void this.stopTunnel(); });
        Toggle({ type: ToggleType.Switch, isOn: this.autoStart })
          .margin({ left: 10 })
          .onChange((v: boolean) => { this.autoStart = v; });
      }.margin({ bottom: 10 });

      // Settings (minimal)
      Row() {
        Text('Server').width(60).fontSize(12).fontColor(Color.Gray);
        TextInput({ text: this.serverHost, placeholder: 'server host' })
          .layoutWeight(1)
          .onChange((v: string) => { this.serverHost = v; });
      }.margin({ bottom: 6 });
      Row() {
        Text('Ctrl').width(60).fontSize(12).fontColor(Color.Gray);
        TextInput({ text: this.controlPort, placeholder: '19000' })
          .layoutWeight(1)
          .onChange((v: string) => { this.controlPort = v; });
      }.margin({ bottom: 6 });
      Row() {
        Text('DeviceId').width(60).fontSize(12).fontColor(Color.Gray);
        TextInput({ text: this.deviceId, placeholder: 'baozi-device-1' })
          .layoutWeight(1)
          .onChange((v: string) => { this.deviceId = v; });
      }.margin({ bottom: 10 });

      Text('Chat')
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .margin({ bottom: 6 });

      List() {
        ForEach(this.messages, (m: ChatMessage, index: number) => {
          ListItem() {
            Row() {
              if (m.role === 'user') {
                Blank().layoutWeight(1);
              }
              Column() {
                Text(m.role === 'user' ? 'You' : 'Baozi')
                  .fontSize(10)
                  .fontColor(Color.Gray);
                Text(m.content)
                  .fontSize(13)
                  .padding(8)
                  .backgroundColor(m.role === 'user' ? 0xFFE7F3FF : 0xFFF5F5F5)
                  .borderRadius(8);
              }.width('80%');
              if (m.role !== 'user') {
                Blank().layoutWeight(1);
              }
            }
          }
        }, (m: ChatMessage, index: number) => `${index}-${m.t}`);
      }
      .layoutWeight(1)
      .width('100%');

      Row() {
        TextInput({ text: this.chatInput, placeholder: '输入指令或自然语言…' })
          .layoutWeight(1)
          .onChange((v: string) => { this.chatInput = v; });
        Button('Send')
          .margin({ left: 10 })
          .onClick(() => {
            const t = this.chatInput;
            this.chatInput = '';
            this.pushMsg('user', t);
            void this.handleUserText(t);
          });
      }
      .margin({ top: 10 });

      Text('Logs (tunnel/internal)')
        .fontSize(12)
        .fontColor(Color.Gray)
        .margin({ top: 10, bottom: 4 });
      List() {
        ForEach(this.logs, (line: string, index: number) => {
          ListItem() { Text(line).fontSize(10).width('100%'); }
        }, (line: string, index: number) => `${index}-${line}`);
      }
      .height(120)
      .width('100%');
    }
    .padding(12)
    .height('100%')
    .width('100%');
  }
}
