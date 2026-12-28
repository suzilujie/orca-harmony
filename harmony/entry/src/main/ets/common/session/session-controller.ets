/**
 * 会话控制器（session controller）：把连接（直连 E2EE 或云端中继）、连接监督器、RPC 客户端与终端订阅管理器接在一起。
 * 建连：监督器每次尝试用工厂新建一条连接，文本与二进制事件转给 RPC 客户端；
 * 主机带 relay 配置时走中继工厂：优先续期凭据，其次配对邀请；认证成功后由凭据协调器安装或确认续期凭据，
 * 并把更新的主机记录经 onHostUpdated 交回上层保存。中继明确拒绝凭据（relay-hello 4401）时停止重试。
 * 认证成功：先 attach 终端订阅管理器再通知上层；掉线：先 suspend 订阅管理器再拒绝在途请求，
 * 由监督器按退避策略安排下一次重试；本类不负责配对存储与页面状态。
 */

import { PairedHost, RelayResumeCredentialRecord } from '../store/pairing-store';
import {
  DirectConnectionSupervisor,
  DirectConnectionState,
  SupervisedConnection,
  SupervisedConnectionEvents,
  SupervisedConnectionFactory
} from '../transport/direct-connection-supervisor';
import { DirectE2eeConnection } from '../transport/direct-e2ee-connection';
import { DirectRpcClient } from '../rpc/direct-rpc-client';
import { ReconnectPolicy } from '../network/reconnect-policy';
import { TerminalSubscriptionManager } from '../terminal/terminal-subscription-manager';
import {
  RelayCredentialSelection,
  RelayCredentialUnavailableError,
  RelayConnectionFactory,
  RelayDialState,
  createRelayConnectionFactory,
  describeRelayError,
  isRelayCredentialRejection,
  selectRelayCredential
} from './relay-session';
import { RelayCredentialCoordinator, RelayCredentialCoordinatorOptions } from './relay-credential-coordinator';

export type SessionConnectionFactory = (events: SupervisedConnectionEvents, host: PairedHost) => SupervisedConnection;

export interface SessionControllerOptions {
  host: PairedHost;
  clientId?: string;
  requestTimeoutMs?: number;
  policy?: ReconnectPolicy;
  now?: () => number;
  schedule?: (callback: () => void, delayMs: number) => number;
  cancelSchedule?: (timerId: number) => void;
  createConnection?: SessionConnectionFactory;
  /** 中继续期凭据安装成功或确认续期后回调，参数是带最新 relayResume 的主机记录。 */
  onHostUpdated?: (host: PairedHost) => void;
  /** 中继续期令牌随机源，默认系统安全随机；测试可注入确定字节。 */
  relayRandom?: (length: number) => Uint8Array;
  onStateChange?: (state: DirectConnectionState, error: Error | null) => void;
  onConnected?: () => void;
  onDisconnected?: (error: Error) => void;
}

interface FormattedFailure {
  error: Error;
  fatal: boolean;
}

function formattedFailure(error: Error, fatal: boolean): FormattedFailure {
  const result: FormattedFailure = { error: error, fatal: fatal };
  return result;
}

const DEFAULT_CLIENT_ID = 'harmony';

function defaultConnectionFactory(events: SupervisedConnectionEvents, host: PairedHost): SupervisedConnection {
  return new DirectE2eeConnection({
    endpoint: host.endpoint,
    deviceToken: host.deviceToken,
    hostPublicKeyB64: host.hostPublicKeyB64,
    onClosed: events.onClosed,
    onError: events.onError,
    onText: events.onText,
    onBinary: events.onBinary
  });
}

class SessionConnectionFactoryAdapter implements SupervisedConnectionFactory {
  private readonly createConnection: SessionConnectionFactory;
  private readonly host: PairedHost;

  constructor(createConnection: SessionConnectionFactory, host: PairedHost) {
    this.createConnection = createConnection;
    this.host = host;
  }

  create(events: SupervisedConnectionEvents): SupervisedConnection {
    return this.createConnection(events, this.host);
  }
}

export class SessionController {
  readonly host: PairedHost;
  readonly rpc: DirectRpcClient;
  readonly terms: TerminalSubscriptionManager;
  private readonly options: SessionControllerOptions;
  private readonly supervisor: DirectConnectionSupervisor;
  private readonly relayMode: boolean;
  private readonly relayDialState: RelayDialState = { kind: null, token: null };
  private readonly coordinator: RelayCredentialCoordinator;
  private currentHost: PairedHost;
  private lastState: DirectConnectionState = 'idle';
  private lastFailure: Error | null = null;
  private lastBookkeepingFailure: Error | null = null;
  private credentialRejected: boolean = false;
  private disposed: boolean = false;

  constructor(options: SessionControllerOptions) {
    this.options = options;
    this.host = options.host;
    this.currentHost = options.host;
    this.relayMode = options.host.relay !== undefined;
    const clientId = options.clientId !== undefined ? options.clientId : DEFAULT_CLIENT_ID;
    this.rpc = new DirectRpcClient({
      sendText: (plaintext: string): boolean => this.supervisor.sendText(plaintext),
      deviceToken: options.host.deviceToken,
      requestTimeoutMs: options.requestTimeoutMs
    });
    this.terms = new TerminalSubscriptionManager({ rpc: this.rpc, clientId: clientId });
    const create = this.resolveConnectionFactory();
    const factory = new SessionConnectionFactoryAdapter(create, options.host);
    const coordinatorOptions: RelayCredentialCoordinatorOptions = {
      onCredentialPersisted: (record: RelayResumeCredentialRecord): void => {
        this.handleCredentialPersisted(record);
      },
      onError: (error: Error): void => {
        this.lastBookkeepingFailure = error;
      }
    };
    if (options.relayRandom !== undefined) {
      coordinatorOptions.random = options.relayRandom;
    }
    this.coordinator = new RelayCredentialCoordinator(coordinatorOptions);
    this.supervisor = new DirectConnectionSupervisor({
      factory: factory,
      policy: options.policy,
      now: options.now,
      schedule: options.schedule,
      cancelSchedule: options.cancelSchedule,
      onStateChange: (state: DirectConnectionState): void => {
        this.lastState = state;
        this.emitState(state);
      },
      onConnected: (): void => {
        this.terms.attach();
        this.beginRelayBookkeeping();
        const callback = options.onConnected;
        if (callback !== undefined) {
          callback();
        }
      },
      onDisconnected: (error: Error): void => {
        const formatted = this.formatFailure(error);
        this.lastFailure = formatted.error;
        if (formatted.fatal) {
          this.credentialRejected = true;
        }
        this.terms.suspend();
        this.coordinator.cancelPending();
        this.rpc.handleDisconnected(formatted.error);
        const callback = options.onDisconnected;
        if (callback !== undefined) {
          callback(formatted.error);
        }
        if (formatted.fatal) {
          this.supervisor.stop();
        }
      },
      onText: (plaintext: string): void => {
        this.rpc.handleText(plaintext);
      },
      onBinary: (bytes: Uint8Array): void => {
        this.rpc.handleBinary(bytes);
      }
    });
  }

  /** 当前连接模式：主机带中继配置走 relay，否则走局域网直连。 */
  mode(): 'direct' | 'relay' {
    return this.relayMode ? 'relay' : 'direct';
  }

  /** 启动连接循环；重复调用由监督器忽略。 */
  start(): void {
    if (this.disposed) {
      return;
    }
    this.supervisor.start();
  }

  stop(): void {
    this.terms.suspend();
    this.coordinator.cancelPending();
    this.supervisor.stop();
  }

  dispose(): void {
    if (this.disposed) {
      return;
    }
    this.disposed = true;
    this.terms.suspend();
    this.coordinator.dispose();
    this.supervisor.stop();
    this.rpc.dispose();
  }

  state(): DirectConnectionState {
    return this.lastState;
  }

  lastError(): Error | null {
    return this.lastFailure;
  }

  consecutiveFailures(): number {
    return this.supervisor.consecutiveFailures();
  }

  /** 中继凭据被中继明确拒绝（4401），连接循环已停止。 */
  credentialWasRejected(): boolean {
    return this.credentialRejected;
  }

  /** 最近一次中继凭据记账失败的原因，供诊断；无失败为 null。 */
  relayBookkeepingError(): Error | null {
    return this.lastBookkeepingFailure;
  }

  private nowMs(): number {
    return this.options.now !== undefined ? this.options.now() : Date.now();
  }

  private resolveConnectionFactory(): SessionConnectionFactory {
    const injected = this.options.createConnection;
    if (injected !== undefined) {
      return injected;
    }
    if (!this.relayMode) {
      return defaultConnectionFactory;
    }
    const relayFactory: RelayConnectionFactory = createRelayConnectionFactory(
      (): PairedHost => this.currentHost,
      this.relayDialState,
      { now: this.options.now }
    );
    return relayFactory;
  }

  private currentSelection(): RelayCredentialSelection | null {
    const kind = this.relayDialState.kind;
    const token = this.relayDialState.token;
    if ((kind !== 'invite' && kind !== 'resume') || token === null || token.length === 0) {
      return null;
    }
    const selection: RelayCredentialSelection = { kind: kind, token: token };
    return selection;
  }

  private beginRelayBookkeeping(): void {
    if (!this.relayMode) {
      return;
    }
    let selection = this.currentSelection();
    if (selection === null) {
      // 未经过中继工厂（如测试注入连接）时按当前主机记录补选凭据。
      try {
        selection = selectRelayCredential(this.currentHost, this.nowMs());
      } catch (error) {
        return;
      }
    }
    if (selection === null) {
      return;
    }
    const request = (method: string, params?: Object | null): Promise<Object | null> => {
      return this.rpc.request(method, params !== undefined ? params : null);
    };
    this.coordinator.handleConnected(request, this.currentHost, selection).then((record: RelayResumeCredentialRecord | null): void => {
      if (record !== null) {
        // 持久化回调已在协调器内部触发，这里无需再处理。
      }
    }, (_error: Object): void => {
      // 协调器内部已兜底，不向外抛错。
    });
  }

  private handleCredentialPersisted(record: RelayResumeCredentialRecord): void {
    const base = this.currentHost;
    const relay = base.relay;
    if (relay === undefined) {
      return;
    }
    const updated: PairedHost = {
      endpoint: base.endpoint,
      deviceToken: base.deviceToken,
      hostPublicKeyB64: base.hostPublicKeyB64,
      pairedDeviceId: base.pairedDeviceId,
      savedAt: base.savedAt,
      relay: relay,
      relayResume: record
    };
    this.currentHost = updated;
    const callback = this.options.onHostUpdated;
    if (callback !== undefined) {
      callback(updated);
    }
  }

  private formatFailure(error: Error): FormattedFailure {
    if (this.relayMode) {
      const text = describeRelayError(error);
      if (text !== null) {
        return formattedFailure(new Error(text), isRelayCredentialRejection(error));
      }
    }
    if (error instanceof RelayCredentialUnavailableError) {
      // 邀请已过期且无续期凭据：重试不会自己好起来，等用户重新配对。
      return formattedFailure(error as Error, true);
    }
    return formattedFailure(error, false);
  }

  private emitState(state: DirectConnectionState): void {
    const callback = this.options.onStateChange;
    if (callback !== undefined) {
      callback(state, this.lastFailure);
    }
  }
}
