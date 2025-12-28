import { TunnelClient, TunnelStatus } from '../tunnel/TunnelClient';
import { BackgroundKeepAlive } from '../tunnel/BackgroundKeepAlive';
import type common from '@ohos.app.ability.common';
import type { CmdResultMessage } from '../tunnel/TunnelProtocol';

@Entry
@Component
struct Index {
  @State serverHost: string = '192.168.31.50';
  @State controlPort: string = '19000';
  @State localHdcHost: string = '127.0.0.1';
  @State localHdcPort: string = '10190';
  @State deviceId: string = 'harmony-device-1';
  @State autoStart: boolean = true;
  @State statusText: string = 'disconnected';
  @State forwardText: string = '';
  @State logs: string[] = [];

  @State tapX: string = '300';
  @State tapY: string = '800';
  @State swipeX1: string = '450';
  @State swipeY1: string = '1000';
  @State swipeX2: string = '450';
  @State swipeY2: string = '300';
  @State swipeSpeed: string = '1000';
  @State inputX: string = '300';
  @State inputY: string = '800';
  @State inputText: string = 'hello';
  @State startBundle: string = 'com.huawei.settings';
  @State startAbility: string = 'EntryAbility';

  private startedOnce: boolean = false;
  private bg: BackgroundKeepAlive = new BackgroundKeepAlive((line: string) => this.pushLog(line));
  private client: TunnelClient = new TunnelClient(
    (line: string) => this.pushLog(line),
    (s: TunnelStatus) => this.onStatus(s)
  );

  private pushLog(line: string): void {
    this.logs = [...this.logs, `${new Date().toISOString()} ${line}`].slice(-200);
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

  private async runCmd(name: string, fn: () => Promise<CmdResultMessage>): Promise<void> {
    try {
      this.pushLog(`[cmd] ${name} start`);
      const r = await fn();
      this.pushLog(`[cmd] ${name} ok=${r.ok} exitCode=${r.exitCode}`);
      if (r.stdout) {
        this.pushLog(`[cmd] ${name} stdout: ${r.stdout.trim()}`);
      }
      if (r.stderr) {
        this.pushLog(`[cmd] ${name} stderr: ${r.stderr.trim()}`);
      }
    } catch (e) {
      this.pushLog(`[cmd] ${name} failed: ${String(e)}`);
    }
  }

  private async cmdHome(): Promise<void> {
    await this.runCmd('HOME', async () => {
      const r = await this.client.keyEvent(1);
      return r;
    });
  }

  private async cmdBack(): Promise<void> {
    await this.runCmd('BACK', async () => {
      const r = await this.client.keyEvent(2);
      return r;
    });
  }

  private async cmdTap(): Promise<void> {
    const x = this.parseIntOr(this.tapX, 300);
    const y = this.parseIntOr(this.tapY, 800);
    await this.runCmd(`tap(${x},${y})`, async () => {
      const r = await this.client.tap(x, y);
      return r;
    });
  }

  private async cmdSwipe(): Promise<void> {
    const x1 = this.parseIntOr(this.swipeX1, 450);
    const y1 = this.parseIntOr(this.swipeY1, 1000);
    const x2 = this.parseIntOr(this.swipeX2, 450);
    const y2 = this.parseIntOr(this.swipeY2, 300);
    const speed = this.parseIntOr(this.swipeSpeed, 1000);
    await this.runCmd(`swipe(${x1},${y1}→${x2},${y2},speed=${speed})`, async () => {
      const r = await this.client.swipe(x1, y1, x2, y2, speed);
      return r;
    });
  }

  private async cmdInputText(): Promise<void> {
    const x = this.parseIntOr(this.inputX, 300);
    const y = this.parseIntOr(this.inputY, 800);
    const text = this.inputText;
    await this.runCmd(`inputText(${x},${y},len=${text.length})`, async () => {
      const r = await this.client.inputText(x, y, text);
      return r;
    });
  }

  private async cmdListApps(): Promise<void> {
    await this.runCmd('listApps', async () => {
      const r = await this.client.listApps(false);
      return r;
    });
  }

  private async cmdStartApp(): Promise<void> {
    const b = this.startBundle.trim();
    const a = this.startAbility.trim();
    await this.runCmd(`startApp(${b}/${a})`, async () => {
      const r = await this.client.startApp(b, a);
      return r;
    });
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
      } else {
        this.pushLog('[bg] getContext() returned undefined; skip keepalive');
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

  aboutToAppear(): void {
    if (this.autoStart && !this.startedOnce) {
      this.startedOnce = true;
      void this.startTunnel();
    }
  }

  build() {
    Column() {
      Text('LocalHdc (reverse HDC tunnel)')
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .margin({ bottom: 6 });

      Text(`Status: ${this.statusText}${this.forwardText ? `  forward=${this.forwardText}` : ''}`)
        .fontSize(12)
        .fontColor(Color.Gray)
        .margin({ bottom: 12 });

      Row() {
        Text('Server').width(70).fontSize(12).fontColor(Color.Gray);
        TextInput({ text: this.serverHost, placeholder: 'server ip/host' })
          .layoutWeight(1)
          .onChange((v: string) => { this.serverHost = v; });
      }.margin({ bottom: 8 });

      Row() {
        Text('CtrlPort').width(70).fontSize(12).fontColor(Color.Gray);
        TextInput({ text: this.controlPort, placeholder: '19000' })
          .layoutWeight(1)
          .onChange((v: string) => { this.controlPort = v; });
      }.margin({ bottom: 8 });

      Row() {
        Text('DeviceId').width(70).fontSize(12).fontColor(Color.Gray);
        TextInput({ text: this.deviceId, placeholder: 'device id' })
          .layoutWeight(1)
          .onChange((v: string) => { this.deviceId = v; });
      }.margin({ bottom: 8 });

      Row() {
        Text('HDC Host').width(70).fontSize(12).fontColor(Color.Gray);
        TextInput({ text: this.localHdcHost, placeholder: '127.0.0.1' })
          .layoutWeight(1)
          .onChange((v: string) => { this.localHdcHost = v; });
      }.margin({ bottom: 8 });

      Row() {
        Text('HDC Port').width(70).fontSize(12).fontColor(Color.Gray);
        TextInput({ text: this.localHdcPort, placeholder: '10190' })
          .layoutWeight(1)
          .onChange((v: string) => { this.localHdcPort = v; });
      }.margin({ bottom: 12 });

      Row() {
        Button('Start').onClick(() => { void this.startTunnel(); });
        Button('Stop').margin({ left: 10 }).onClick(() => { void this.stopTunnel(); });
        Toggle({ type: ToggleType.Switch, isOn: this.autoStart })
          .margin({ left: 10 })
          .onChange((v: boolean) => {
            this.autoStart = v;
            this.pushLog(`[ui] autoStart=${v}`);
          });
        Button('Clear').margin({ left: 10 }).onClick(() => { this.logs = []; });
      }.margin({ bottom: 10 });

      Text('Remote Commands (via RemoteHdc + hdc/uitest)')
        .fontSize(14)
        .fontWeight(FontWeight.Medium)
        .margin({ bottom: 6 });

      Row() {
        Button('HOME').onClick(() => { void this.cmdHome(); });
        Button('BACK').margin({ left: 10 }).onClick(() => { void this.cmdBack(); });
        Button('List Apps').margin({ left: 10 }).onClick(() => { void this.cmdListApps(); });
      }.margin({ bottom: 10 });

      Row() {
        Text('Tap').width(40).fontSize(12).fontColor(Color.Gray);
        TextInput({ text: this.tapX, placeholder: 'x' })
          .width(90)
          .onChange((v: string) => { this.tapX = v; });
        TextInput({ text: this.tapY, placeholder: 'y' })
          .width(90)
          .margin({ left: 6 })
          .onChange((v: string) => { this.tapY = v; });
        Button('Send').margin({ left: 10 }).onClick(() => { void this.cmdTap(); });
      }.margin({ bottom: 8 });

      Row() {
        Text('Swipe').width(40).fontSize(12).fontColor(Color.Gray);
        TextInput({ text: this.swipeX1, placeholder: 'x1' }).width(70).onChange((v: string) => { this.swipeX1 = v; });
        TextInput({ text: this.swipeY1, placeholder: 'y1' }).width(70).margin({ left: 6 }).onChange((v: string) => { this.swipeY1 = v; });
        TextInput({ text: this.swipeX2, placeholder: 'x2' }).width(70).margin({ left: 6 }).onChange((v: string) => { this.swipeX2 = v; });
        TextInput({ text: this.swipeY2, placeholder: 'y2' }).width(70).margin({ left: 6 }).onChange((v: string) => { this.swipeY2 = v; });
        TextInput({ text: this.swipeSpeed, placeholder: 'speed' }).width(90).margin({ left: 6 }).onChange((v: string) => { this.swipeSpeed = v; });
        Button('Send').margin({ left: 10 }).onClick(() => { void this.cmdSwipe(); });
      }.margin({ bottom: 8 });

      Row() {
        Text('Input').width(40).fontSize(12).fontColor(Color.Gray);
        TextInput({ text: this.inputX, placeholder: 'x' })
          .width(70)
          .onChange((v: string) => { this.inputX = v; });
        TextInput({ text: this.inputY, placeholder: 'y' })
          .width(70)
          .margin({ left: 6 })
          .onChange((v: string) => { this.inputY = v; });
        TextInput({ text: this.inputText, placeholder: 'text' })
          .layoutWeight(1)
          .margin({ left: 6 })
          .onChange((v: string) => { this.inputText = v; });
        Button('Send').margin({ left: 10 }).onClick(() => { void this.cmdInputText(); });
      }.margin({ bottom: 10 });

      Row() {
        Text('Start').width(40).fontSize(12).fontColor(Color.Gray);
        TextInput({ text: this.startBundle, placeholder: 'bundleName' })
          .layoutWeight(1)
          .onChange((v: string) => { this.startBundle = v; });
      }.margin({ bottom: 6 });
      Row() {
        Text('Ability').width(40).fontSize(12).fontColor(Color.Gray);
        TextInput({ text: this.startAbility, placeholder: 'abilityName' })
          .layoutWeight(1)
          .onChange((v: string) => { this.startAbility = v; });
        Button('Send').margin({ left: 10 }).onClick(() => { void this.cmdStartApp(); });
      }.margin({ bottom: 12 });

      Text('Logs:').fontSize(12).fontColor(Color.Gray).margin({ bottom: 4 });
      List() {
        ForEach(this.logs, (line: string, index: number) => {
          ListItem() { Text(line).fontSize(11).width('100%'); }
        }, (line: string, index: number) => `${index}-${line}`);
      }
      .layoutWeight(1)
      .width('100%');

      Text('Note: keep this app foreground for prototype stability.')
        .fontSize(12)
        .fontColor(Color.Gray)
        .margin({ top: 8 });
    }
    .padding(12)
    .height('100%')
    .width('100%');
  }
}
