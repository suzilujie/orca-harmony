/**
 * 直连连接监督器（direct connection supervisor）：管理建连—认证—掉线—退避重连的循环。
 * 每次尝试新建一条底层连接（工厂可替换，测试注入假连接）；失败或掉线时按 ReconnectPolicy 排下一次重试，
 * 重连成功触发 onConnected，由上层重新发送订阅；连接稳定满 30s 后的掉线会归零失败计数。
 * 文本与二进制负载只转发当前有效尝试的，旧连接迟到的回调按 generation 丢弃。
 */

import { ReconnectPolicy } from '../network/reconnect-policy';

export type DirectConnectionState = 'idle' | 'connecting' | 'connected' | 'waiting' | 'stopped';

export interface SupervisedConnectionEvents {
  onClosed: (code: number, reason: string) => void;
  onError: (error: Error) => void;
  onText: (plaintext: string) => void;
  onBinary: (bytes: Uint8Array) => void;
}

export interface SupervisedConnection {
  connect(): Promise<void>;
  isAuthenticated(): boolean;
  sendText(plaintext: string): boolean;
  close(): void;
}

export interface SupervisedConnectionFactory {
  create(events: SupervisedConnectionEvents): SupervisedConnection;
}

export interface DirectConnectionSupervisorOptions {
  factory: SupervisedConnectionFactory;
  policy?: ReconnectPolicy;
  now?: () => number;
  schedule?: (callback: () => void, delayMs: number) => number;
  cancelSchedule?: (timerId: number) => void;
  onStateChange?: (state: DirectConnectionState) => void;
  onConnected?: () => void;
  onDisconnected?: (error: Error) => void;
  onRetryScheduled?: (delayMs: number, failures: number) => void;
  onText?: (plaintext: string) => void;
  onBinary?: (bytes: Uint8Array) => void;
}

export class DirectConnectionSupervisor {
  private readonly options: DirectConnectionSupervisorOptions;
  private readonly policy: ReconnectPolicy;
  private state: DirectConnectionState = 'idle';
  private connection: SupervisedConnection | null = null;
  private retryTimer: number | null = null;
  private generation: number = 0;
  private connectedAt: number = -1;

  constructor(options: DirectConnectionSupervisorOptions) {
    this.options = options;
    this.policy = options.policy !== undefined ? options.policy : new ReconnectPolicy();
  }

  stateValue(): DirectConnectionState {
    return this.state;
  }

  consecutiveFailures(): number {
    return this.policy.consecutiveFailures();
  }

  /** 启动连接循环；运行中重复调用忽略。 */
  start(): void {
    if (this.state === 'connecting' || this.state === 'connected' || this.state === 'waiting') {
      return;
    }
    this.generation += 1;
    this.connectedAt = -1;
    this.policy.reset();
    this.openAttempt(this.generation);
  }

  /** 停止循环：取消失败重试定时器并关闭当前连接。 */
  stop(): void {
    this.generation += 1;
    this.clearRetryTimer();
    const active = this.connection;
    this.connection = null;
    this.connectedAt = -1;
    if (active !== null) {
      active.close();
    }
    this.setState('stopped');
  }

  /** 仅在已认证连接上发送文本；其余状态返回 false。 */
  sendText(plaintext: string): boolean {
    const active = this.connection;
    if (this.state !== 'connected' || active === null || !active.isAuthenticated()) {
      return false;
    }
    return active.sendText(plaintext);
  }

  private openAttempt(gen: number): void {
    this.setState('connecting');
    const events: SupervisedConnectionEvents = {
      onClosed: (code: number, reason: string): void => {
        const suffix = reason.length > 0 ? ' ' + reason : '';
        this.attemptFailed(gen, new Error('Connection closed (' + code + suffix + ')'));
      },
      onError: (error: Error): void => {
        this.attemptFailed(gen, error);
      },
      onText: (plaintext: string): void => {
        if (gen === this.generation && this.state === 'connected') {
          this.emitText(plaintext);
        }
      },
      onBinary: (bytes: Uint8Array): void => {
        if (gen === this.generation && this.state === 'connected') {
          this.emitBinary(bytes);
        }
      }
    };
    let connection: SupervisedConnection;
    try {
      connection = this.options.factory.create(events);
    } catch (error) {
      this.attemptFailed(gen, asError(error));
      return;
    }
    this.connection = connection;
    connection.connect().then(
      (): void => {
        this.attemptConnected(gen);
      },
      (error: Object): void => {
        this.attemptFailed(gen, asError(error));
      }
    );
  }

  private attemptConnected(gen: number): void {
    if (gen !== this.generation || this.state === 'stopped') {
      return;
    }
    this.connectedAt = this.now();
    this.setState('connected');
    const callback = this.options.onConnected;
    if (callback !== undefined) {
      callback();
    }
  }

  private attemptFailed(gen: number, error: Error): void {
    if (gen !== this.generation || this.state === 'stopped') {
      return;
    }
    // 先推进 generation，让本次连接之后迟到的回调与 connect 结果全部作废。
    this.generation += 1;
    const active = this.connection;
    this.connection = null;
    if (active !== null) {
      active.close();
    }
    const connectedAt = this.connectedAt;
    this.connectedAt = -1;
    if (this.state === 'connected' && connectedAt >= 0) {
      this.policy.noteConnectionDuration(this.now() - connectedAt);
    }
    this.setState('waiting');
    const onDisconnected = this.options.onDisconnected;
    if (onDisconnected !== undefined) {
      onDisconnected(error);
    }
    this.scheduleRetry();
  }

  private scheduleRetry(): void {
    this.clearRetryTimer();
    const delayMs = this.policy.recordFailure();
    const failures = this.policy.consecutiveFailures();
    const onRetryScheduled = this.options.onRetryScheduled;
    if (onRetryScheduled !== undefined) {
      onRetryScheduled(delayMs, failures);
    }
    const schedule = this.options.schedule !== undefined ? this.options.schedule : defaultSchedule;
    const gen = this.generation;
    this.retryTimer = schedule((): void => {
      this.retryTimer = null;
      if (gen === this.generation && this.state === 'waiting') {
        this.openAttempt(gen);
      }
    }, delayMs);
  }

  private clearRetryTimer(): void {
    if (this.retryTimer === null) {
      return;
    }
    const cancel = this.options.cancelSchedule !== undefined ? this.options.cancelSchedule : defaultCancelSchedule;
    cancel(this.retryTimer);
    this.retryTimer = null;
  }

  private emitText(plaintext: string): void {
    const callback = this.options.onText;
    if (callback !== undefined) {
      callback(plaintext);
    }
  }

  private emitBinary(bytes: Uint8Array): void {
    const callback = this.options.onBinary;
    if (callback !== undefined) {
      callback(bytes);
    }
  }

  private setState(next: DirectConnectionState): void {
    if (this.state === next) {
      return;
    }
    this.state = next;
    const callback = this.options.onStateChange;
    if (callback !== undefined) {
      callback(next);
    }
  }

  private now(): number {
    return this.options.now !== undefined ? this.options.now() : Date.now();
  }
}

function defaultSchedule(callback: () => void, delayMs: number): number {
  return setTimeout(callback, delayMs);
}

function defaultCancelSchedule(timerId: number): void {
  clearTimeout(timerId);
}

function asError(value: Object): Error {
  if (value instanceof Error) {
    return value;
  }
  return new Error(typeof value === 'string' ? value as string : 'Connection attempt failed');
}
