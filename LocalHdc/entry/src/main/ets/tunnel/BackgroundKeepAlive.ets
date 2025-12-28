import type { BusinessError } from '@ohos.base';
import backgroundTaskManager from '@ohos.resourceschedule.backgroundTaskManager';
import wantAgent, { WantAgent } from '@ohos.app.ability.wantAgent';
import type Want from '@ohos.app.ability.Want';
import type common from '@ohos.app.ability.common';

export class BackgroundKeepAlive {
  private continuousStarted: boolean = false;
  private suspendRequestId: number | null = null;
  private readonly onLog: (line: string) => void;

  constructor(onLog: (line: string) => void) {
    this.onLog = onLog;
  }

  async start(ctx: common.UIAbilityContext): Promise<void> {
    this.ensureSuspendDelay();
    await this.ensureContinuousTask(ctx);
  }

  async stop(ctx: common.UIAbilityContext): Promise<void> {
    if (this.suspendRequestId !== null) {
      try {
        backgroundTaskManager.cancelSuspendDelay(this.suspendRequestId);
        this.onLog(`[bg] cancelSuspendDelay ok requestId=${this.suspendRequestId}`);
      } catch (e) {
        this.onLog(`[bg] cancelSuspendDelay failed: ${String(e)}`);
      } finally {
        this.suspendRequestId = null;
      }
    }

    if (this.continuousStarted) {
      try {
        await backgroundTaskManager.stopBackgroundRunning(ctx);
        this.onLog('[bg] stopBackgroundRunning ok');
      } catch (e) {
        this.onLog(`[bg] stopBackgroundRunning failed: ${String(e)}`);
      } finally {
        this.continuousStarted = false;
      }
    }
  }

  private ensureSuspendDelay(): void {
    if (this.suspendRequestId !== null) {
      return;
    }
    try {
      const info = backgroundTaskManager.requestSuspendDelay('LocalHdcTunnel', () => {
        this.onLog('[bg] suspend delay expired (app may be suspended)');
      });
      this.suspendRequestId = info.requestId;
      this.onLog(`[bg] requestSuspendDelay ok requestId=${info.requestId} actualDelayMs=${info.actualDelayTime}`);
    } catch (e) {
      this.onLog(`[bg] requestSuspendDelay failed: ${String(e)}`);
    }
  }

  private async ensureContinuousTask(ctx: common.UIAbilityContext): Promise<void> {
    if (this.continuousStarted) {
      return;
    }
    try {
      const agent = await this.buildWantAgent(ctx);
      if (!agent) {
        this.onLog('[bg] getWantAgent returned null/undefined');
        return;
      }
      try {
        await backgroundTaskManager.startBackgroundRunning(
          ctx,
          backgroundTaskManager.BackgroundMode.DATA_TRANSFER,
          agent
        );
        this.continuousStarted = true;
        this.onLog('[bg] startBackgroundRunning ok (DATA_TRANSFER)');
        return;
      } catch (e) {
        const be = e as BusinessError;
        this.onLog(`[bg] startBackgroundRunning(DATA_TRANSFER) failed: code=${String(be?.code)} msg=${String(be?.message ?? e)}`);
      }

      // Fallback: some builds only allow audio modes for third-party apps.
      await backgroundTaskManager.startBackgroundRunning(
        ctx,
        backgroundTaskManager.BackgroundMode.AUDIO_PLAYBACK,
        agent
      );
      this.continuousStarted = true;
      this.onLog('[bg] startBackgroundRunning ok (AUDIO_PLAYBACK)');
    } catch (e) {
      const be = e as BusinessError;
      this.onLog(`[bg] startBackgroundRunning failed: code=${String(be?.code)} msg=${String(be?.message ?? e)}`);
    }
  }

  private async buildWantAgent(ctx: common.UIAbilityContext): Promise<WantAgent | null> {
    const abilityName: string = ctx.abilityInfo.name || 'EntryAbility';
    const bundleName: string = ctx.abilityInfo.bundleName || 'com.lfr.uitest';
    const want: Want = { bundleName, abilityName } as Want;
    const info: wantAgent.WantAgentInfo = {
      wants: [want],
      actionType: wantAgent.OperationType.START_ABILITY,
      requestCode: 0,
      actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
    };

    try {
      const agent = await wantAgent.getWantAgent(info);
      return agent ?? null;
    } catch (e) {
      this.onLog(`[bg] getWantAgent failed: ${String(e)}`);
      return null;
    }
  }
}
