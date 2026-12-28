/**
 * 直连 RPC 客户端（direct RPC client）：请求-响应按 id 匹配回包，另支持同一 id 连发多帧的流式请求（subscribe）。
 * 流式协议见 direct-rpc-streams.ets；终端二进制流帧由 handleBinary 交给路由器。不处理重连与通用事件推送。
 * 请求信封字段顺序与移动端 rpc-envelope-fields.ts 一致：id, deviceToken, method, params。
 */

import {
  DirectRpcStreamCallbacks,
  DirectRpcStreamHandle,
  DirectRpcStreams
} from './direct-rpc-streams';
import type { DirectRpcSubscription } from './direct-rpc-streams';

export type { DirectRpcSubscription } from './direct-rpc-streams';

export interface DirectRpcClientOptions {
  sendText: (plaintext: string) => boolean;
  deviceToken: string;
  requestTimeoutMs?: number;
}

export interface DirectRpcRequestFrame {
  id: string;
  deviceToken: string;
  method: string;
  params?: Object;
}

type JsonMap = Record<string, Object | null>;

interface PendingRequest {
  id: string;
  method: string;
  resolve: (result: Object | null) => void;
  reject: (error: Object) => void;
  timer: number;
}

const DEFAULT_REQUEST_TIMEOUT_MS = 15000;

export class DirectRpcError extends Error {
  readonly code: string;
  readonly method: string;

  constructor(code: string, message: string, method: string) {
    super(message);
    this.name = 'DirectRpcError';
    this.code = code;
    this.method = method;
  }
}

export class DirectRpcClient {
  private readonly options: DirectRpcClientOptions;
  private readonly streams: DirectRpcStreams = new DirectRpcStreams();
  private nextId: number = 0;
  private pending: PendingRequest[] = [];
  private disposed: boolean = false;

  constructor(options: DirectRpcClientOptions) {
    this.options = options;
  }

  /** requestTimeoutMs 只覆盖这一次调用（例如发送等待交接需要更长超时），缺省用连接默认值 */
  request(method: string, params?: Object | null, requestTimeoutMs?: number): Promise<Object | null> {
    if (this.disposed) {
      return Promise.reject(new Error('RPC client disposed'));
    }
    this.nextId += 1;
    const id = 'harmony-' + this.nextId;
    return new Promise<Object | null>((resolve, reject) => {
      const timeoutMs = requestTimeoutMs !== undefined
        ? requestTimeoutMs
        : (this.options.requestTimeoutMs !== undefined
          ? this.options.requestTimeoutMs
          : DEFAULT_REQUEST_TIMEOUT_MS);
      const timer = setTimeout(() => {
        this.removePending(id);
        reject(new Error('RPC request timeout: ' + method));
      }, timeoutMs);
      const entry: PendingRequest = {
        id: id,
        method: method,
        resolve: resolve,
        reject: reject,
        timer: timer
      };
      this.pending.push(entry);

      const frame: DirectRpcRequestFrame = {
        id: id,
        deviceToken: this.options.deviceToken,
        method: method
      };
      if (params !== undefined && params !== null) {
        frame.params = params;
      }
      const sent = this.options.sendText(JSON.stringify(frame));
      if (!sent) {
        this.removePending(id);
        clearTimeout(timer);
        reject(new Error('RPC transport is not ready'));
      }
    });
  }

  /**
   * 发送流式请求（streaming request）：同一 id 的 `streaming: true` 帧作为事件回调；
   * 服务端 `type: 'end'`、收尾帧触发 onClosed，错误帧触发 onError。
   */
  subscribe(method: string, params: Object | null, callbacks: DirectRpcStreamCallbacks): DirectRpcSubscription {
    this.nextId += 1;
    const id = 'harmony-' + this.nextId;
    const entry = this.streams.open(id, callbacks);
    const handle = new DirectRpcStreamHandle(entry, this.streams);
    if (this.disposed) {
      this.streams.fail(entry, new Error('RPC client disposed'));
      return handle;
    }
    const frame: DirectRpcRequestFrame = {
      id: id,
      deviceToken: this.options.deviceToken,
      method: method
    };
    if (params !== null) {
      frame.params = params;
    }
    let sent = false;
    try {
      sent = this.options.sendText(JSON.stringify(frame));
    } catch (error) {
      sent = false;
    }
    if (!sent) {
      this.streams.fail(entry, new Error('RPC transport is not ready'));
    }
    return handle;
  }

  /** 接收物理信道解出的二进制负载；终端流帧按 streamId 路由到已登记的流，其余忽略。 */
  handleBinary(bytes: Uint8Array): void {
    if (this.disposed) {
      return;
    }
    this.streams.handleBinary(bytes);
  }

  /** 接收物理信道解出的明文文本；无法解析或没有匹配 id 的帧直接忽略。 */
  handleText(plaintext: string): void {
    let parsed: Object | null = null;
    try {
      parsed = JSON.parse(plaintext) as Object | null;
    } catch (error) {
      return;
    }
    const map = asJsonMap(parsed);
    if (map === null) {
      return;
    }
    const id = readString(map, 'id');
    if (id === null) {
      return;
    }
    if (this.streams.handleFrame(id, map)) {
      return;
    }
    const entry = this.takePending(id);
    if (entry === null) {
      return;
    }
    clearTimeout(entry.timer);
    if (readBoolean(map, 'ok') === true) {
      const resultMember = readMember(map, 'result');
      const result: Object | null = resultMember !== undefined ? resultMember : null;
      entry.resolve(result);
      return;
    }
    const errorMap = asJsonMap(readMember(map, 'error'));
    const code = readString(errorMap, 'code');
    const message = readString(errorMap, 'message');
    const rpcError: DirectRpcError = new DirectRpcError(
      code !== null ? code : 'rpc_error',
      message !== null ? message : 'RPC request failed',
      entry.method
    );
    entry.reject(rpcError);
  }

  /** 连接断开时拒绝所有等待中的请求。 */
  handleDisconnected(error?: Error): void {
    const failure = error !== undefined ? error : new Error('RPC connection closed');
    const entries = this.pending;
    this.pending = [];
    for (let i = 0; i < entries.length; i++) {
      clearTimeout(entries[i].timer);
      entries[i].reject(failure);
    }
    this.streams.failAll(failure);
  }

  dispose(): void {
    this.disposed = true;
    this.streams.failAll(new Error('RPC client disposed'));
    const entries = this.pending;
    this.pending = [];
    for (let i = 0; i < entries.length; i++) {
      clearTimeout(entries[i].timer);
      entries[i].reject(new Error('RPC client disposed'));
    }
  }

  private takePending(id: string): PendingRequest | null {
    for (let i = 0; i < this.pending.length; i++) {
      if (this.pending[i].id === id) {
        const entry = this.pending[i];
        this.pending.splice(i, 1);
        return entry;
      }
    }
    return null;
  }

  private removePending(id: string): void {
    for (let i = 0; i < this.pending.length; i++) {
      if (this.pending[i].id === id) {
        this.pending.splice(i, 1);
        return;
      }
    }
  }
}

function asJsonMap(value: Object | null | undefined): JsonMap | null {
  if (value === null || value === undefined) {
    return null;
  }
  if (typeof value !== 'object' || Array.isArray(value)) {
    return null;
  }
  return value as JsonMap;
}

function readMember(map: JsonMap | null, key: string): Object | null | undefined {
  if (map === null) {
    return undefined;
  }
  const value: Object | null | undefined = map[key];
  return value;
}

function readString(map: JsonMap | null, key: string): string | null {
  const value = readMember(map, key);
  if (typeof value !== 'string') {
    return null;
  }
  return value as string;
}

function readBoolean(map: JsonMap | null, key: string): boolean | null {
  const value = readMember(map, key);
  if (typeof value !== 'boolean') {
    return null;
  }
  return value as boolean;
}
