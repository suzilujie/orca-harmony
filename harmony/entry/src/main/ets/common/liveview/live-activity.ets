/**
 * 实况窗（Live View）：把主机连接状态与工作区概览推成一条本机实况窗，点胶囊回到应用。
 * 系统未开启实况窗或设备不支持时返回错误文案并静默降级，不影响主流程。
 */

import { liveViewManager } from '@kit.LiveViewKit';
import { common, wantAgent, WantAgent } from '@kit.AbilityKit';

const LIVE_ID = 10001;
const LIVE_EVENT = 'ORCA_WORKSPACE_ACTIVITY';
const BUNDLE_NAME = 'com.example.orcaharmony';
const ABILITY_NAME = 'EntryAbility';

export class LiveActivity {
  private started = false;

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

  private buildView(title: string, text: string, agent: WantAgent): liveViewManager.LiveView {
    return {
      id: LIVE_ID,
      event: LIVE_EVENT,
      liveViewData: {
        primary: {
          title: title,
          content: [{ text: text }],
          keepTime: 300,
          clickAction: agent
        },
        capsule: {
          type: liveViewManager.CapsuleType.CAPSULE_TYPE_TEXT,
          status: 1,
          title: 'Orca',
          content: text
        }
      }
    };
  }

  /** 首次调用创建实况窗，之后调用只更新内容；返回空串表示成功，否则为提示文案。 */
  async show(title: string, text: string): Promise<string> {
    try {
      const enabled = await liveViewManager.isLiveViewEnabled();
      if (!enabled) {
        return '系统未开启实况窗';
      }
      const agent = await this.buildWantAgent();
      const view = this.buildView(title, text, agent);
      if (this.started) {
        await liveViewManager.updateLiveView(view);
      } else {
        await liveViewManager.startLiveView(view);
        this.started = true;
      }
      return '';
    } catch (error) {
      return '实况窗不可用：' + (error as Error).message;
    }
  }

  /** 结束实况窗。 */
  async hide(): Promise<void> {
    if (!this.started) {
      return;
    }
    this.started = false;
    try {
      await liveViewManager.stopLiveView({
        id: LIVE_ID,
        event: LIVE_EVENT,
        liveViewData: {
          primary: {}
        }
      });
    } catch (error) {
    }
  }
}
