/**
 * 直连 RPC 的流式请求登记表（streaming request registry）与终端二进制流接入。
 * 协议对齐主机端 dispatch 信封与移动端 rpc-client-stream-registry.ts：
 * 打开帧/事件帧带 `streaming: true`，同一 id 连发；`result.type === 'end'` 或非 streaming 的收尾帧结束流；
 * `ok: false` 以错误结束流；`result.type === 'subscribed'` 且带数字 streamId 时把后续二进制终端帧接到该流的 onEvent。
 */

import {
  TerminalStreamEvent,
  TerminalStreamRouter
} from '../terminal/terminal-stream-router';

export type RpcStreamFields = Record<string, Object | null>;

/** 流请求被主机拒绝时抛出的结构化错误：除 wire 错误码外，保留 refusal 的 code 与 details.reason。 */
export class DirectRpcStreamError extends Error {
  readonly code: string;
  readonly refusalCode: string;
  readonly refusalReason: string;

  constructor(code: string, rpcMessage: string, refusalCode: string, refusalReason: string) {
    super(code + ': ' + rpcMessage);
    this.name = 'DirectRpcStreamError';
    this.code = code;
    this.refusalCode = refusalCode;
    this.refusalReason = refusalReason;
  }
}

export interface DirectRpcStreamCallbacks {
  onEvent: (event: Object) => void;
  onError: (error: Error) => void;
  onClosed: () => void;
}

export interface DirectRpcSubscription {
  readonly requestId: string;
  close(): void;
}

export interface DirectRpcStreamEntry {
  readonly id: string;
  readonly callbacks: DirectRpcStreamCallbacks;
  readonly terminalStreamIds: number[];
  closed: boolean;
}

export class DirectRpcStreams {
  private readonly entries: DirectRpcStreamEntry[] = [];
  private readonly router: TerminalStreamRouter = new TerminalStreamRouter();

  open(id: string, callbacks: DirectRpcStreamCallbacks): DirectRpcStreamEntry {
    const entry: DirectRpcStreamEntry = {
      id: id,
      callbacks: callbacks,
      terminalStreamIds: [],
      closed: false
    };
    this.entries.push(entry);
    return entry;
  }

  /** 处理某个 id 的文本响应；属于流请求返回 true，否则 false 交回普通请求匹配。 */
  handleFrame(id: string, map: RpcStreamFields): boolean {
    const entry = this.find(id);
    if (entry === null) {
      return false;
    }
    if (entry.closed) {
      return true;
    }
    if (map['ok'] !== true) {
      const errorMap = asFields(map['error']);
      const code = errorMap === null ? null : readString(errorMap, 'code');
      const message = errorMap === null ? null : readString(errorMap, 'message');
      const refusal = readRefusal(errorMap);
      const refusalCode = refusal === null ? '' : (readString(refusal, 'code') ?? '');
      const refusalReason = readRefusalReason(refusal);
      this.finish(entry, asError(new DirectRpcStreamError(
        code ?? 'rpc_error',
        message ?? 'RPC stream failed',
        refusalCode,
        refusalReason
      )));
      return true;
    }
    const result = map['result'];
    if (map['streaming'] !== true) {
      // 收尾帧：主机处理器返回或订阅已被注销。旧主机的首帧 scrollback 文本也走这里透传一次。
      const resultMap = asFields(result);
      if (resultMap !== null && readString(resultMap, 'type') === 'scrollback') {
        entry.callbacks.onEvent(resultMap as Object);
      }
      this.finish(entry, null);
      return true;
    }
    this.handleStreamingResult(entry, result);
    return true;
  }

  /** 把二进制负载交给终端流路由器（decoded streamId 决定落到哪个流的 onEvent）。 */
  handleBinary(bytes: Uint8Array): void {
    this.router.handle(bytes);
  }

  /** 本地取消：静默移除，不再回调 onClosed。 */
  close(entry: DirectRpcStreamEntry): void {
    if (entry.closed) {
      return;
    }
    entry.closed = true;
    this.remove(entry);
  }

  /** 传输断开或客户端销毁：所有未结束的流以同一错误结束。 */
  failAll(error: Error): void {
    const active = this.entries.slice();
    for (let i = 0; i < active.length; i++) {
      this.finish(active[i], error);
    }
  }

  /** 单个流以错误结束（发送失败、销毁时已创建未发出的流）。 */
  fail(entry: DirectRpcStreamEntry, error: Error): void {
    this.finish(entry, error);
  }

  private handleStreamingResult(entry: DirectRpcStreamEntry, result: Object | null | undefined): void {
    if (result === null || result === undefined) {
      return;
    }
    const resultMap = asFields(result);
    if (resultMap === null) {
      entry.callbacks.onEvent(result as Object);
      return;
    }
    const type = readString(resultMap, 'type');
    if (type === 'end') {
      this.finish(entry, null);
      return;
    }
    if (type === 'subscribed') {
      const streamId = readNumber(resultMap, 'streamId');
      if (streamId !== null) {
        this.router.register(streamId, (event: TerminalStreamEvent): void => {
          entry.callbacks.onEvent(event as Object);
        });
        entry.terminalStreamIds.push(streamId);
      }
    }
    entry.callbacks.onEvent(resultMap as Object);
  }

  private finish(entry: DirectRpcStreamEntry, error: Error | null): void {
    if (entry.closed) {
      return;
    }
    entry.closed = true;
    this.remove(entry);
    if (error !== null) {
      entry.callbacks.onError(error);
    } else {
      entry.callbacks.onClosed();
    }
  }

  private remove(entry: DirectRpcStreamEntry): void {
    const index = this.entries.indexOf(entry);
    if (index >= 0) {
      this.entries.splice(index, 1);
    }
    for (let i = 0; i < entry.terminalStreamIds.length; i++) {
      this.router.unregister(entry.terminalStreamIds[i]);
    }
    entry.terminalStreamIds.length = 0;
  }

  private find(id: string): DirectRpcStreamEntry | null {
    for (let i = 0; i < this.entries.length; i++) {
      if (this.entries[i].id === id) {
        return this.entries[i];
      }
    }
    return null;
  }
}

export class DirectRpcStreamHandle implements DirectRpcSubscription {
  readonly requestId: string;
  private readonly entry: DirectRpcStreamEntry;
  private readonly streams: DirectRpcStreams;

  constructor(entry: DirectRpcStreamEntry, streams: DirectRpcStreams) {
    this.requestId = entry.id;
    this.entry = entry;
    this.streams = streams;
  }

  close(): void {
    this.streams.close(this.entry);
  }
}

function asFields(value: Object | null | undefined): RpcStreamFields | null {
  if (value === null || value === undefined || typeof value !== 'object' || Array.isArray(value)) {
    return null;
  }
  return value as RpcStreamFields;
}

function readString(fields: RpcStreamFields, key: string): string | null {
  const value = fields[key];
  return typeof value === 'string' ? value as string : null;
}

function readNumber(fields: RpcStreamFields, key: string): number | null {
  const value = fields[key];
  return typeof value === 'number' && Number.isFinite(value as number) ? value as number : null;
}

/** ArkTS 不允许把 Error 子类直接传给 Error 形参，这里先收窄为 Error 再交给回调。 */
function asError(error: Object): Error {
  if (error instanceof Error) {
    return error;
  }
  return new Error('RPC stream failed');
}

/** 读取 error.data.refusal（主机 agent-session 拒绝信封），不存在时返回 null。 */
function readRefusal(errorMap: RpcStreamFields | null): RpcStreamFields | null {
  if (errorMap === null) {
    return null;
  }
  const data = asFields(errorMap['data']);
  if (data === null) {
    return null;
  }
  return asFields(data['refusal']);
}

/** 读取 refusal.details.reason（如 clientCapabilityMissing / hostDisabled），缺省为空串。 */
function readRefusalReason(refusal: RpcStreamFields | null): string {
  if (refusal === null) {
    return '';
  }
  const details = asFields(refusal['details']);
  if (details === null) {
    return '';
  }
  return readString(details, 'reason') ?? '';
}
