import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { getCurrentHandoff } from '../common/handoff/handoff-bridge';
import {
  decodeHandoff,
  encodeHandoff,
  encodeHandoffJson,
  HANDOFF_PENDING_KEY
} from '../common/handoff/handoff-state';

const DOMAIN = 0x0000;

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onCreate');
    AppStorage.setOrCreate<string>(HANDOFF_PENDING_KEY, '');
    this.queueHandoff(want);
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onNewWant');
    this.queueHandoff(want);
  }

  /** 应用接续源端：把当前会话写进 want 参数交给对端；没有可流转会话时拒绝。 */
  onContinue(wantParam: Record<string, Object>): AbilityConstant.OnContinueResult {
    const current = getCurrentHandoff();
    if (current === null) {
      return AbilityConstant.OnContinueResult.REJECT;
    }
    encodeHandoff(current, wantParam);
    return AbilityConstant.OnContinueResult.AGREE;
  }

  /** 应用接续目标端：want 里带流转会话时暂存到 AppStorage，由 Index 连上主机后跳转。 */
  private queueHandoff(want: Want): void {
    const state = decodeHandoff(want.parameters);
    if (state === null) {
      return;
    }
    AppStorage.setOrCreate<string>(HANDOFF_PENDING_KEY, encodeHandoffJson(state));
  }

  onDestroy(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    // Main window is created, set main page for this ability
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageCreate');

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'testTag', 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, 'testTag', 'Succeeded in loading the content.');
    });

    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    } catch (err) {
      hilog.error(DOMAIN, 'testTag', 'Failed to set colorMode. Cause: %{public}s', JSON.stringify(err));
    }
  }

  onWindowStageDestroy(): void {
    // Main window is destroyed, release UI related resources
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    // Ability has brought to foreground
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onForeground');
  }

  onBackground(): void {
    // Ability has back to background
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onBackground');
  }
}