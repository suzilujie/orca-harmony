/**
 * 聊天客户端（agent chat client）：封装一个会话的订阅与变更调用。
 * 订阅走 agentSession.subscribe，把快照、批次、重置事件合并成聊天行；
 * 发送、停止、审批、提问与继续都带同一份变更信封（mutation envelope），信封里的
 * 期望运行栅栏（expectedRuntimeFence）跟随最近一次事件更新。
 */

import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { DirectRpcClient, DirectRpcSubscription } from '../rpc/direct-rpc-client';
import {
  buildEnvelope,
  ChatRow,
  EnvelopeParams,
  mergeRows,
  MutationEnvelope,
  parseMutationResult,
  parseSubscribeEvent,
  SubscribeEvent
} from './agent-session-protocol';

export interface AgentChatCallbacks {
  onUpdate: () => void;
  onError: (message: string) => void;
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

interface ContinueFields {
  turnItemId: string;
}

interface ContinueParams extends EnvelopeParams {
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
  private fenceValue: string | null = null;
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
        this.callbacks.onError('会话订阅出错：' + error.message);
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
      this.callbacks.onError('会话订阅出错：' + event.message);
    }
    this.callbacks.onUpdate();
  }

  private applyEvent(event: SubscribeEvent): void {
    if (event.fence !== null) {
      this.fenceValue = event.fence;
    }
    const settled = event.settledOperationIds;
    for (let i = 0; i < settled.length; i++) {
      if (settled[i] === this.pendingOperationId) {
        this.pendingOperationId = '';
      }
    }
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
      const parsed = parseMutationResult(result);
      if (!parsed.ok) {
        if (envelope.clientOperationId === this.pendingOperationId) {
          this.pendingOperationId = '';
        }
        return parsed.refusalMessage;
      }
      if (parsed.fence !== null) {
        this.fenceValue = parsed.fence;
      }
      if (parsed.settledOperationId === envelope.clientOperationId) {
        this.pendingOperationId = '';
      }
      return '';
    }, (error: Object): string => {
      if (envelope.clientOperationId === this.pendingOperationId) {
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
    return this.dispatch(envelope, this.rpc.request('agentSession.send', params), true);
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

  /** 继续被中断的回合，参数是回合条目的 id */
  continueInterrupted(turnItemId: string): Promise<string> {
    const blocked = this.guard();
    if (blocked.length > 0) {
      return Promise.resolve(blocked);
    }
    const fields: ContinueFields = { turnItemId: turnItemId };
    const envelope = this.envelopeFor('agentSession.continueInterrupted', fields);
    const params: ContinueParams = { envelope: envelope, turnItemId: turnItemId };
    return this.dispatch(envelope, this.rpc.request('agentSession.continueInterrupted', params), false);
  }
}
