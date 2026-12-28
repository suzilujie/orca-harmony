/**
 * 后台保活（background keep-alive）：已连上主机时申请 dataTransfer 类型长时任务，
 * 退到后台仍保持 WebSocket 与本地通知；断开或退出时停止长时任务。申请失败静默忽略（如无权限）。
 */

import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { common, wantAgent, WantAgent } from '@kit.AbilityKit';

const BUNDLE_NAME = 'com.example.orcaharmony';
const ABILITY_NAME = 'EntryAbility';

export class BackgroundKeepAlive {
  private running = false;

  private async buildWantAgent(): Promise<WantAgent> {
    const info: wantAgent.WantAgentInfo = {
      wants: [{
        bundleName: BUNDLE_NAME,
        abilityName: ABILITY_NAME
      }],
      operationType: wantAgent.OperationType.START_ABILITY,
      requestCode: 0
    };
    return await wantAgent.getWantAgent(info);
  }

  async start(context: common.UIAbilityContext): Promise<boolean> {
    if (this.running) {
      return true;
    }
    try {
      const agent = await this.buildWantAgent();
      await backgroundTaskManager.startBackgroundRunning(context,
        backgroundTaskManager.BackgroundMode.DATA_TRANSFER, agent);
      this.running = true;
      return true;
    } catch (error) {
      return false;
    }
  }

  async stop(context: common.UIAbilityContext): Promise<void> {
    if (!this.running) {
      return;
    }
    this.running = false;
    try {
      await backgroundTaskManager.stopBackgroundRunning(context);
    } catch (error) {
    }
  }
}
