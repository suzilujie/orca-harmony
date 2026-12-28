/**
 * 通知订阅（notification feed）：连接后订阅主机 notifications.subscribe，把 type='notification' 的事件交给通知出口。
 * 与移动端一致带 includeDesktopSuppressed: true；连接掉线时由上层 stop()，重连后再 start()。
 */

import { DirectRpcClient, DirectRpcSubscription } from '../rpc/direct-rpc-client';
import { LocalNotificationContent, parseNotificationEvent } from './notification-models';

export interface NotificationSink {
  publish(content: LocalNotificationContent): void;
}

interface NotificationSubscribeParams {
  includeDesktopSuppressed: boolean;
}

export class NotificationFeed {
  private readonly rpc: DirectRpcClient;
  private readonly sink: NotificationSink;
  private readonly onStateNote: ((note: string) => void) | null;
  private subscription: DirectRpcSubscription | null = null;
  private disposed: boolean = false;
  private receivedCount: number = 0;

  constructor(rpc: DirectRpcClient, sink: NotificationSink, onStateNote?: (note: string) => void) {
    this.rpc = rpc;
    this.sink = sink;
    this.onStateNote = onStateNote !== undefined ? onStateNote : null;
  }

  start(): void {
    if (this.disposed || this.subscription !== null) {
      return;
    }
    const params: NotificationSubscribeParams = { includeDesktopSuppressed: true };
    this.subscription = this.rpc.subscribe('notifications.subscribe', params, {
      onEvent: (event: Object): void => {
        this.receivedCount += 1;
        const content = parseNotificationEvent(event);
        if (content !== null) {
          this.sink.publish(content);
        }
      },
      onError: (error: Error): void => {
        this.note('通知订阅出错：' + error.message);
        this.subscription = null;
      },
      onClosed: (): void => {
        this.subscription = null;
      }
    });
  }

  stop(): void {
    const active = this.subscription;
    this.subscription = null;
    if (active !== null) {
      active.close();
    }
  }

  dispose(): void {
    this.disposed = true;
    this.stop();
  }

  getReceivedCount(): number {
    return this.receivedCount;
  }

  private note(text: string): void {
    if (this.onStateNote !== null) {
      this.onStateNote(text);
    }
  }
}
