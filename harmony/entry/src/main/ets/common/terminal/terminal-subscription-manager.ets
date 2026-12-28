/**
 * 终端订阅管理器（terminal subscription manager）：保存“期望订阅”清单，配合连接监督器在重连后重新订阅。
 * 在线（attach）时登记即打开；掉线（suspend）时静默丢弃本地句柄，不逐个发 terminal.unsubscribe；
 * 再次认证后 attach() 按清单重开新流（新 requestId），调用方在重连后无需重新登记。
 */

import { DirectRpcClient } from '../rpc/direct-rpc-client';
import { HarmonyTerminalSubscription, TerminalViewport } from './terminal-subscribe-client';

export interface TerminalSubscriptionCallbacks {
  onEvent: (event: Object) => void;
  onError: (error: Error) => void;
  onClosed: () => void;
}

export interface TerminalSubscriptionManagerOptions {
  rpc: DirectRpcClient;
  clientId: string;
}

interface WantedSubscription {
  terminal: string;
  viewport: TerminalViewport | null;
  intent: string | null;
  callbacks: TerminalSubscriptionCallbacks;
  active: HarmonyTerminalSubscription | null;
}

export class TerminalSubscriptionManager {
  private readonly options: TerminalSubscriptionManagerOptions;
  private readonly wanted: WantedSubscription[] = [];
  private attached: boolean = false;

  constructor(options: TerminalSubscriptionManagerOptions) {
    this.options = options;
  }

  isAttached(): boolean {
    return this.attached;
  }

  /** 正在监听的订阅数（期望清单中已打开句柄的条数）。 */
  activeCount(): number {
    let count = 0;
    for (let i = 0; i < this.wanted.length; i++) {
      if (this.wanted[i].active !== null) {
        count += 1;
      }
    }
    return count;
  }

  has(terminal: string): boolean {
    return this.indexOf(terminal) >= 0;
  }

  /** 登记期望订阅；已存在则替换回调与参数并重新打开；在线时立即打开。 */
  subscribe(
    terminal: string,
    callbacks: TerminalSubscriptionCallbacks,
    viewport?: TerminalViewport | null,
    intent?: string | null
  ): void {
    const viewportValue = viewport !== undefined && viewport !== null ? viewport : null;
    const intentValue = intent !== undefined && intent !== null ? intent : null;
    const index = this.indexOf(terminal);
    if (index >= 0) {
      const existing = this.wanted[index];
      existing.viewport = viewportValue;
      existing.intent = intentValue;
      existing.callbacks = callbacks;
      const previous = existing.active;
      existing.active = null;
      if (previous !== null) {
        previous.close();
      }
      if (this.attached) {
        this.openWanted(existing);
      }
      return;
    }
    const entry: WantedSubscription = {
      terminal: terminal,
      viewport: viewportValue,
      intent: intentValue,
      callbacks: callbacks,
      active: null
    };
    this.wanted.push(entry);
    if (this.attached) {
      this.openWanted(entry);
    }
  }

  /** 取消订阅：移出期望清单；已有句柄时发 terminal.unsubscribe 并本地关闭。 */
  unsubscribe(terminal: string): void {
    const index = this.indexOf(terminal);
    if (index < 0) {
      return;
    }
    const entry = this.wanted[index];
    this.wanted.splice(index, 1);
    const active = entry.active;
    entry.active = null;
    if (active !== null) {
      active.close();
    }
  }

  /** 连接已认证：按期望清单打开或重开订阅。 */
  attach(): void {
    this.attached = true;
    for (let i = 0; i < this.wanted.length; i++) {
      this.openWanted(this.wanted[i]);
    }
  }

  /** 连接断开：静默丢弃当前句柄，等待下次 attach() 重新订阅。 */
  suspend(): void {
    this.attached = false;
    for (let i = 0; i < this.wanted.length; i++) {
      const entry = this.wanted[i];
      const active = entry.active;
      entry.active = null;
      if (active !== null) {
        active.detach();
      }
    }
  }

  private openWanted(entry: WantedSubscription): void {
    if (entry.active !== null) {
      return;
    }
    const callbacks = entry.callbacks;
    let wrapperRef: HarmonyTerminalSubscription | null = null;
    const wrapper = new HarmonyTerminalSubscription({
      rpc: this.options.rpc,
      terminal: entry.terminal,
      clientId: this.options.clientId,
      viewport: entry.viewport,
      intent: entry.intent,
      onEvent: (event: Object): void => {
        callbacks.onEvent(event);
      },
      onError: (error: Error): void => {
        if (entry.active === wrapperRef) {
          entry.active = null;
        }
        callbacks.onError(error);
      },
      onClosed: (): void => {
        if (entry.active === wrapperRef) {
          entry.active = null;
        }
        callbacks.onClosed();
      }
    });
    wrapperRef = wrapper;
    entry.active = wrapper;
    wrapper.open();
  }

  private indexOf(terminal: string): number {
    for (let i = 0; i < this.wanted.length; i++) {
      if (this.wanted[i].terminal === terminal) {
        return i;
      }
    }
    return -1;
  }
}
