/**
 * 会话控制器（session controller）：把直连 E2EE 连接、连接监督器、RPC 客户端与终端订阅管理器接在一起。
 * 建连：监督器每次尝试用工厂新建一条 DirectE2eeConnection，文本与二进制事件转给 RPC 客户端；
 * 认证成功：先 attach 终端订阅管理器再通知上层；掉线：先 suspend 订阅管理器再拒绝在途请求，
 * 由监督器按退避策略安排下一次重试；本类不负责配对存储与页面状态。
 */

import { PairedHost } from '../store/pairing-store';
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
  onStateChange?: (state: DirectConnectionState, error: Error | null) => void;
  onConnected?: () => void;
  onDisconnected?: (error: Error) => void;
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
  private lastState: DirectConnectionState = 'idle';
  private lastFailure: Error | null = null;
  private disposed: boolean = false;

  constructor(options: SessionControllerOptions) {
    this.options = options;
    this.host = options.host;
    const clientId = options.clientId !== undefined ? options.clientId : DEFAULT_CLIENT_ID;
    this.rpc = new DirectRpcClient({
      sendText: (plaintext: string): boolean => this.supervisor.sendText(plaintext),
      deviceToken: options.host.deviceToken,
      requestTimeoutMs: options.requestTimeoutMs
    });
    this.terms = new TerminalSubscriptionManager({ rpc: this.rpc, clientId: clientId });
    const create = options.createConnection !== undefined ? options.createConnection : defaultConnectionFactory;
    const factory = new SessionConnectionFactoryAdapter(create, options.host);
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
        const callback = options.onConnected;
        if (callback !== undefined) {
          callback();
        }
      },
      onDisconnected: (error: Error): void => {
        this.lastFailure = error;
        this.terms.suspend();
        this.rpc.handleDisconnected(error);
        const callback = options.onDisconnected;
        if (callback !== undefined) {
          callback(error);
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

  /** 启动连接循环；重复调用由监督器忽略。 */
  start(): void {
    if (this.disposed) {
      return;
    }
    this.supervisor.start();
  }

  stop(): void {
    this.terms.suspend();
    this.supervisor.stop();
  }

  dispose(): void {
    if (this.disposed) {
      return;
    }
    this.disposed = true;
    this.terms.suspend();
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

  private emitState(state: DirectConnectionState): void {
    const callback = this.options.onStateChange;
    if (callback !== undefined) {
      callback(state, this.lastFailure);
    }
  }
}
