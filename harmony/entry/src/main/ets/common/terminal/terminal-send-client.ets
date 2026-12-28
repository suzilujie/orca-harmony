/**
 * 终端输入发送（terminal send client）：把编码好的终端字节串经 terminal.send 发给主机。
 * 参数对齐主机端 TerminalSend 契约：{ terminal, text, enter?, interrupt?, client: { id, type: 'mobile' } }；
 * 返回 { send: { handle, accepted, bytesWritten, refusedReason? } }，accepted=false 是主机拒绝写入而非异常。
 * 请求按 FIFO 串行发送，避免同一终端上的输入乱序；网络或 RPC 错误原样抛给调用方，不做自动重试。
 */

import { DirectRpcClient } from '../rpc/direct-rpc-client';

export interface TerminalSendClientRef {
  id: string;
  type: string;
}

export interface TerminalSendParams {
  terminal: string;
  text: string;
  enter?: boolean;
  interrupt?: boolean;
  client: TerminalSendClientRef;
}

export interface TerminalSendOutcome {
  accepted: boolean;
  bytesWritten: number;
  refusedReason: string | null;
}

export interface TerminalSendRequest {
  text: string;
  enter?: boolean;
  interrupt?: boolean;
}

export interface TerminalSendClientOptions {
  rpc: DirectRpcClient;
  terminal: string;
  clientId: string;
}

type JsonMap = Record<string, Object | null>;

function asJsonMap(value: Object | null | undefined): JsonMap | null {
  if (value === null || value === undefined) {
    return null;
  }
  if (typeof value !== 'object' || Array.isArray(value)) {
    return null;
  }
  return value as JsonMap;
}

/** 拼装 terminal.send 参数；enter 与 interrupt 只在显式给出时才带上。 */
export function buildTerminalSendParams(
  terminal: string,
  clientId: string,
  request: TerminalSendRequest
): TerminalSendParams {
  const params: TerminalSendParams = {
    terminal: terminal,
    text: request.text,
    client: { id: clientId, type: 'mobile' }
  };
  if (request.enter !== undefined) {
    params.enter = request.enter;
  }
  if (request.interrupt !== undefined) {
    params.interrupt = request.interrupt;
  }
  return params;
}

/** 解析 terminal.send 结果；缺少 send 对象时抛错，accepted/bits 字段缺失按未写入处理。 */
export function parseTerminalSendResult(result: Object | null): TerminalSendOutcome {
  const resultMap = asJsonMap(result);
  const sendMap = resultMap === null ? null : asJsonMap(resultMap['send']);
  if (sendMap === null) {
    throw new Error('Invalid terminal.send result');
  }
  const accepted = sendMap['accepted'] === true;
  const bytesValue = sendMap['bytesWritten'];
  const bytesWritten = typeof bytesValue === 'number' && Number.isFinite(bytesValue as number) &&
    (bytesValue as number) >= 0 ? bytesValue as number : 0;
  const reasonValue = sendMap['refusedReason'];
  const refusedReason = typeof reasonValue === 'string' ? reasonValue as string : null;
  return { accepted: accepted, bytesWritten: bytesWritten, refusedReason: refusedReason };
}

interface QueuedSend {
  request: TerminalSendRequest;
  resolve: (outcome: TerminalSendOutcome) => void;
  reject: (error: Object) => void;
}

export class TerminalSendClient {
  private readonly options: TerminalSendClientOptions;
  private readonly queue: QueuedSend[] = [];
  private active: boolean = false;
  private disposed: boolean = false;

  constructor(options: TerminalSendClientOptions) {
    this.options = options;
  }

  /** 发送一段已编码的终端输入文本。 */
  sendText(text: string): Promise<TerminalSendOutcome> {
    const request: TerminalSendRequest = { text: text };
    return this.enqueue(request);
  }

  /** 发送带 enter / interrupt 的请求。 */
  send(request: TerminalSendRequest): Promise<TerminalSendOutcome> {
    return this.enqueue(request);
  }

  /** 销毁后拒绝新的发送请求，不再发出帧。 */
  dispose(): void {
    this.disposed = true;
  }

  private enqueue(request: TerminalSendRequest): Promise<TerminalSendOutcome> {
    if (this.disposed) {
      return Promise.reject(new Error('Terminal send client disposed'));
    }
    return new Promise<TerminalSendOutcome>((resolve: (outcome: TerminalSendOutcome) => void,
      reject: (error: Object) => void): void => {
      this.queue.push({ request: request, resolve: resolve, reject: reject });
      this.pump();
    });
  }

  private pump(): void {
    if (this.active || this.queue.length === 0) {
      return;
    }
    const item = this.queue.shift();
    if (item === undefined) {
      return;
    }
    this.active = true;
    const params = buildTerminalSendParams(this.options.terminal, this.options.clientId, item.request);
    this.options.rpc.request('terminal.send', params).then(
      (result: Object | null): void => {
        this.active = false;
        try {
          item.resolve(parseTerminalSendResult(result));
        } catch (error) {
          item.reject(error as Object);
        }
        this.pump();
      },
      (error: Object): void => {
        this.active = false;
        item.reject(error);
        this.pump();
      }
    );
  }
}
