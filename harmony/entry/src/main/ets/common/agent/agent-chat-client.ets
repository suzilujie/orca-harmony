/**
 * 聊天客户端（agent chat client）：封装一个会话的订阅与变更调用。
 * 订阅走 agentSession.subscribe，把快照、批次、重置事件合并成聊天行；
 * 发送、停止、审批、提问带同一份变更信封（mutation envelope），信封里的
 * 期望运行栅栏（expectedRuntimeFence）跟随最近一次事件前进；继续中断回合是普通参数调用，
 * 只传 sessionId 与 turnItemId，返回 outcome 文案。
 */

import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { DirectRpcClient, DirectRpcSubscription } from '../rpc/direct-rpc-client';
import { DirectRpcStreamError } from '../rpc/direct-rpc-streams';
import {
  buildEnvelope,
  ChatRow,
  EnvelopeParams,
  latestTurnState,
  mergeRows,
  MutationEnvelope,
  parseContinueResult,
  parseMutationResult,
  parseSubscribeEvent,
  SubscribeEvent
} from './agent-session-protocol';
import { describeContinueOutcome } from './agent-session-error-text';

/** 发送请求的单独超时：即使主机在等交接，也留足冷启动时间，不用默认 15 秒 */
const SEND_REQUEST_TIMEOUT_MS = 30000;

export interface AgentChatCallbacks {
  onUpdate: () => void;
  /** message 为可展示错误文本；refusalCode / refusalReason 为主机拒绝信封的 code 与 details.reason，缺省为空串 */
  onError: (message: string, refusalCode: string, refusalReason: string) => void;
  onClosed: () => void;
}

interface SubscribeParams {
  sessionId: string;
}

interface TextBlock {
  type: string;
  text: string;
}

interface SendBody {
  kind: string;
  role: string;
  blocks: TextBlock[];
}

interface SendFields {
  body: SendBody;
}

interface SendParams extends EnvelopeParams {
  body: SendBody;
}

interface CancelFields {
  reason?: string;
}

interface CancelParams extends EnvelopeParams {
}

interface ApprovalFields {
  itemId: string;
  expectedRevision: number;
  optionId: string;
}

interface ApprovalParams extends EnvelopeParams {
  itemId: string;
  expectedRevision: number;
  optionId: string;
}

interface ContinueParams {
  sessionId: string;
  turnItemId: string;
}

function randomUuidHex(): string {
  const random = cryptoFramework.createRandom();
  const bytes = random.generateRandomSync(16).data;
  let out = '';
  for (let i = 0; i < bytes.length; i++) {
    out += bytes[i].toString(16).padStart(2, '0');
  }
  return out;
}

export class AgentChatClient {
  private readonly rpc: DirectRpcClient;
  private readonly sessionId: string;
  private readonly callbacks: AgentChatCallbacks;
  private subscription: DirectRpcSubscription | null = null;
  private fenceValue: number | null = null;
  private rowList: ChatRow[] = [];
  private pendingOperationId: string = '';
  private disposed: boolean = false;

  constructor(rpc: DirectRpcClient, sessionId: string, callbacks: AgentChatCallbacks) {
    this.rpc = rpc;
    this.sessionId = sessionId;
    this.callbacks = callbacks;
  }

  rows(): ChatRow[] {
    return this.rowList;
  }

  isSending(): boolean {
    return this.pendingOperationId.length > 0;
  }

  /** 最近一个回合正在运行（状态 running），用于「停止」显隐与生成中锁定 */
  isWorking(): boolean {
    return latestTurnState(this.rowList) === 'running';
  }

  /** 打开订阅；重连或重复调用时先关掉旧句柄 */
  open(): void {
    if (this.disposed) {
      return;
    }
    this.closeSubscription();
    const params: SubscribeParams = { sessionId: this.sessionId };
    this.subscription = this.rpc.subscribe('agentSession.subscribe', params, {
      onEvent: (event: Object): void => {
        this.handleEvent(event);
      },
      onError: (error: Error): void => {
        const message = '会话订阅出错：' + error.message;
        if (error instanceof DirectRpcStreamError) {
          this.callbacks.onError(message, error.refusalCode, error.refusalReason);
          return;
        }
        this.callbacks.onError(message, '', '');
      },
      onClosed: (): void => {
        this.subscription = null;
        this.callbacks.onClosed();
      }
    });
  }

  close(): void {
    this.disposed = true;
    this.closeSubscription();
  }

  private closeSubscription(): void {
    const subscription = this.subscription;
    this.subscription = null;
    if (subscription !== null) {
      subscription.close();
    }
  }

  private handleEvent(raw: Object): void {
    if (this.disposed) {
      return;
    }
    const event = parseSubscribeEvent(raw);
    this.applyEvent(event);
    if (event.kind === 'end') {
      this.callbacks.onClosed();
    } else if (event.kind === 'error') {
      this.callbacks.onError('会话订阅出错：' + event.message, '', '');
    }
    this.callbacks.onUpdate();
  }

  /** 只前进不后退：迟到的变更响应不能覆盖订阅事件带来的更大 fence */
  private adoptFence(fence: number | null): void {
    if (fence !== null && (this.fenceValue === null || fence > this.fenceValue)) {
      this.fenceValue = fence;
    }
  }

  private applyEvent(event: SubscribeEvent): void {
    this.adoptFence(event.fence);
    if (event.kind === 'snapshot' || event.kind === 'reset') {
      this.rowList = event.rows;
      return;
    }
    if (event.kind === 'batch') {
      this.rowList = mergeRows(this.rowList, event.rows, event.removedIds);
    }
  }

  private envelopeFor(method: string, fields: Object): MutationEnvelope {
    return buildEnvelope(this.sessionId, method, fields, this.fenceValue, randomUuidHex(), Date.now());
  }

  private dispatch(envelope: MutationEnvelope, request: Promise<Object | null>,
    trackPending: boolean): Promise<string> {
    if (trackPending) {
      this.pendingOperationId = envelope.clientOperationId;
    }
    return request.then((result: Object | null): string => {
      // 主机变更结果没有 clientOperationId：请求返回即代表本次发送已交接或被拒绝，这里统一解除锁定
      if (trackPending && envelope.clientOperationId === this.pendingOperationId) {
        this.pendingOperationId = '';
      }
      const parsed = parseMutationResult(result);
      if (!parsed.ok) {
        return parsed.refusalMessage;
      }
      this.adoptFence(parsed.fence);
      return '';
    }, (error: Object): string => {
      if (trackPending && envelope.clientOperationId === this.pendingOperationId) {
        this.pendingOperationId = '';
      }
      const message = (error as Error).message;
      return typeof message === 'string' && message.length > 0 ? message : '请求失败';
    });
  }

  private guard(): string {
    if (this.disposed) {
      return '会话已关闭';
    }
    if (this.pendingOperationId.length > 0) {
      return '上一条操作还在等待主机回应';
    }
    return '';
  }

  /** 发送一条文本消息；失败返回错误文案，成功返回空串 */
  send(text: string): Promise<string> {
    const blocked = this.guard();
    if (blocked.length > 0) {
      return Promise.resolve(blocked);
    }
    const block: TextBlock = { type: 'text', text: text };
    const body: SendBody = { kind: 'message', role: 'user', blocks: [block] };
    const fields: SendFields = { body: body };
    const envelope = this.envelopeFor('agentSession.send', fields);
    const params: SendParams = { envelope: envelope, body: body };
    return this.dispatch(
      envelope,
      this.rpc.request('agentSession.send', params, SEND_REQUEST_TIMEOUT_MS),
      true
    );
  }

  /** 停止当前回合 */
  cancelTurn(): Promise<string> {
    const blocked = this.guard();
    if (blocked.length > 0) {
      return Promise.resolve(blocked);
    }
    const fields: CancelFields = {};
    const envelope = this.envelopeFor('agentSession.cancel', fields);
    const params: CancelParams = { envelope: envelope };
    return this.dispatch(envelope, this.rpc.request('agentSession.cancel', params), false);
  }

  /** 回答审批：带上条目 id、当前修订号与所选选项 id */
  respondApproval(row: ChatRow, optionId: string): Promise<string> {
    const blocked = this.guard();
    if (blocked.length > 0) {
      return Promise.resolve(blocked);
    }
    const fields: ApprovalFields = { itemId: row.itemId, expectedRevision: row.revision, optionId: optionId };
    const envelope = this.envelopeFor('agentSession.respondToApproval', fields);
    const params: ApprovalParams = {
      envelope: envelope,
      itemId: row.itemId,
      expectedRevision: row.revision,
      optionId: optionId
    };
    return this.dispatch(envelope, this.rpc.request('agentSession.respondToApproval', params), false);
  }

  /** 回答提问：同样带条目 id、修订号与选项 id */
  respondQuestion(row: ChatRow, optionId: string): Promise<string> {
    const blocked = this.guard();
    if (blocked.length > 0) {
      return Promise.resolve(blocked);
    }
    const fields: ApprovalFields = { itemId: row.itemId, expectedRevision: row.revision, optionId: optionId };
    const envelope = this.envelopeFor('agentSession.respondToQuestion', fields);
    const params: ApprovalParams = {
      envelope: envelope,
      itemId: row.itemId,
      expectedRevision: row.revision,
      optionId: optionId
    };
    return this.dispatch(envelope, this.rpc.request('agentSession.respondToQuestion', params), false);
  }

  /** 继续被中断的回合：严格只传 { sessionId, turnItemId }，返回按 outcome 区分的提示 */
  continueInterrupted(turnItemId: string): Promise<string> {
    const blocked = this.guard();
    if (blocked.length > 0) {
      return Promise.resolve(blocked);
    }
    const params: ContinueParams = { sessionId: this.sessionId, turnItemId: turnItemId };
    return this.rpc.request('agentSession.continueInterrupted', params).then(
      (result: Object | null): string => {
        console.info('ORCA_CONT raw=' + (result !== null ? JSON.stringify(result) : 'null'));
        const parsed = parseContinueResult(result);
        return describeContinueOutcome(parsed.outcome, parsed.reason);
      },
      (error: Object): string => {
        const message = (error as Error).message;
        return typeof message === 'string' && message.length > 0 ? message : '继续请求失败';
      }
    );
  }
}
