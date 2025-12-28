import { TunnelClient, TunnelStatus } from '../tunnel/TunnelClient';
import { BackgroundKeepAlive } from '../tunnel/BackgroundKeepAlive';
import type common from '@ohos.app.ability.common';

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
