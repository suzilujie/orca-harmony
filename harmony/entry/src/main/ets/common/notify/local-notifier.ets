/**
 * 本地通知（local notifier）：把主机通知事件转成系统通知发布（NotificationKit）。
 * 应用内发布不需要额外权限，首次使用应先调 requestEnable 申请通知开关；发布失败只返回 false，不抛给上层。
 */

import { notificationManager } from '@kit.NotificationKit';
import { common } from '@kit.AbilityKit';
import { LocalNotificationContent } from './notification-models';
import { NotificationSink } from './notification-feed';

const FIRST_NOTIFICATION_ID = 1000;

export class LocalNotifier implements NotificationSink {
  private nextId: number = FIRST_NOTIFICATION_ID;
  private published: number = 0;

  /** 向系统申请通知开关；已打开或无法判断时按当前开关状态返回。 */
  async requestEnable(context: common.UIAbilityContext): Promise<boolean> {
    try {
      await notificationManager.requestEnableNotification(context);
      return true;
    } catch (error) {
      try {
        return await notificationManager.isNotificationEnabled();
      } catch (innerError) {
        return false;
      }
    }
  }

  publish(content: LocalNotificationContent): void {
    const id = this.nextId;
    this.nextId += 1;
    const request: notificationManager.NotificationRequest = {
      id: id,
      content: {
        notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
        normal: {
          title: content.title,
          text: content.body
        }
      }
    };
    notificationManager.publish(request).then((): void => {
      this.published += 1;
    }, (): void => {});
  }

  getPublishedCount(): number {
    return this.published;
  }
}
