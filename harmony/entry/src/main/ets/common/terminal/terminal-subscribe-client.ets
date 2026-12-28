/**
 * 终端订阅客户端（terminal subscribe client）：拼装手机端 terminal.subscribe 参数并包装订阅/取消。
 * 参数对齐共享契约 terminal-stream-params.ts 与移动端 rpc-client-terminal-subscription.ts：
 * 手机端必须带 client.type='mobile' 与 capabilities.terminalBinaryStream=1，主机才走二进制终端流；
 * 另带 capabilities.outputAck=1 申请带 credit 的输出流控，主机在 subscribed 帧回 outputAck: true 与 streamToken
 * （确认由 terminal-output-ack.ets 统计并回报）；取消订阅用独立请求 terminal.unsubscribe，
 * subscriptionId 为 `${terminal}:${clientId}` 并带原请求 requestId。
 */

import { DirectRpcClient, DirectRpcSubscription } from '../rpc/direct-rpc-client';

export interface TerminalViewport {
  cols: number;
  rows: number;
}

export interface TerminalClientRef {
  id: string;
  type: string;
}

export interface TerminalStreamCapabilities {
  terminalBinaryStream: number;
  outputAck: number;
}

export interface TerminalSubscribeParams {
  terminal: string;
  client: TerminalClientRef;
  capabilities: TerminalStreamCapabilities;
  viewport?: TerminalViewport;
  intent?: string;
}

export interface TerminalUnsubscribeClient {
  id: string;
}

export interface TerminalUnsubscribeParams {
  subscriptionId: string;
  client: TerminalUnsubscribeClient;
  requestId: string;
}

export interface TerminalSubscribeArgs {
  terminal: string;
  clientId: string;
  viewport?: TerminalViewport | null;
  intent?: string | null;
}

export interface HarmonyTerminalSubscriptionOptions {
  rpc: DirectRpcClient;
  terminal: string;
  clientId: string;
  viewport?: TerminalViewport | null;
  intent?: string | null;
  onEvent: (event: Object) => void;
  onError: (error: Error) => void;
  onClosed: () => void;
}

/** 构造 terminal.subscribe 参数；viewport 为空时不带，intent 缺省时不带。 */
export function buildTerminalSubscribeParams(args: TerminalSubscribeArgs): TerminalSubscribeParams {
  const params: TerminalSubscribeParams = {
    terminal: args.terminal,
    client: { id: args.clientId, type: 'mobile' },
    capabilities: { terminalBinaryStream: 1, outputAck: 1 }
  };
  if (args.viewport !== undefined && args.viewport !== null) {
    params.viewport = args.viewport;
  }
  if (args.intent !== undefined && args.intent !== null && args.intent.length > 0) {
    params.intent = args.intent;
  }
  return params;
}

/** 构造 terminal.unsubscribe 参数：与移动端一样把 terminal 与 clientId 合成 subscriptionId。 */
export function buildTerminalUnsubscribeParams(
  terminal: string,
  clientId: string,
  requestId: string
): TerminalUnsubscribeParams {
  return {
    subscriptionId: terminal + ':' + clientId,
    client: { id: clientId },
    requestId: requestId
  };
}

export class HarmonyTerminalSubscription {
  private readonly options: HarmonyTerminalSubscriptionOptions;
  private subscription: DirectRpcSubscription | null = null;
  private closed: boolean = false;

  constructor(options: HarmonyTerminalSubscriptionOptions) {
    this.options = options;
  }

  /** 发送订阅请求；已打开时返回同一句柄。 */
  open(): DirectRpcSubscription {
    if (this.closed) {
      throw new Error('Terminal subscription is closed');
    }
    if (this.subscription !== null) {
      return this.subscription;
    }
    const subscribeArgs: TerminalSubscribeArgs = {
      terminal: this.options.terminal,
      clientId: this.options.clientId,
      viewport: this.options.viewport,
      intent: this.options.intent
    };
    const params = buildTerminalSubscribeParams(subscribeArgs);
    const options = this.options;
    const subscription = options.rpc.subscribe('terminal.subscribe', params, {
      onEvent: (event: Object): void => {
        options.onEvent(event);
      },
      onError: (error: Error): void => {
        options.onError(error);
      },
      onClosed: (): void => {
        options.onClosed();
      }
    });
    this.subscription = subscription;
    return subscription;
  }

  /** 当前订阅的请求 id；尚未打开返回 null。 */
  activeRequestId(): string | null {
    return this.subscription === null ? null : this.subscription.requestId;
  }

  /** 静默脱离：只清本地流句柄，不发 terminal.unsubscribe（连接掉线、准备重连时用）。 */
  detach(): void {
    if (this.closed) {
      return;
    }
    this.closed = true;
    const active = this.subscription;
    this.subscription = null;
    if (active !== null) {
      active.close();
    }
  }

  /** 取消订阅：先本地移除流，再非阻塞发 terminal.unsubscribe（回复或错误都忽略）。 */
  close(): void {
    if (this.closed) {
      return;
    }
    this.closed = true;
    const active = this.subscription;
    this.subscription = null;
    if (active === null) {
      return;
    }
    active.close();
    const params = buildTerminalUnsubscribeParams(
      this.options.terminal,
      this.options.clientId,
      active.requestId
    );
    this.options.rpc.request('terminal.unsubscribe', params).then(
      (result: Object | null): void => {
        if (result === null) {
          return;
        }
      },
      (error: Object): void => {
        if (error === null) {
          return;
        }
      }
    );
  }
}
