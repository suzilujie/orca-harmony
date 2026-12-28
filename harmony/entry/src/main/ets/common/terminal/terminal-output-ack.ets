/**
 * 终端输出流控确认（terminal output ack）：按 UTF-16 单元把已消费的 Output 文本回报给主机 credit window。
 * 与移动端 terminal-output-ack.ts 对齐：订阅能力带 outputAck=1，主机在 subscribed 帧回 outputAck: true 与 streamToken；
 * 每个 type='data' 事件按 chunk.length 记欠账，累计满 128 KiB 或自第一笔欠账起 250 ms 时发 terminal.ackOutput；
 * 发送失败（且 token 未换）把单元退回待发并重新计时；token 随每次订阅变化，旧 token 的欠账与回包一律忽略。
 */

export const TERMINAL_OUTPUT_ACK_BATCH_UNITS: number = 128 * 1024;
export const TERMINAL_OUTPUT_ACK_DELAY_MS: number = 250;

export type TerminalAckOutputSender = (streamToken: string, units: number) => Promise<void>;

export interface TerminalOutputAckOptions {
  send: TerminalAckOutputSender;
  batchUnits?: number;
  delayMs?: number;
  isCurrent?: () => boolean;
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

export class TerminalOutputAck {
  private readonly send: TerminalAckOutputSender;
  private readonly batchUnits: number;
  private readonly delayMs: number;
  private readonly isCurrent: (() => boolean) | null;
  private token: string | null = null;
  private pendingUnits: number = 0;
  private flushTimer: number = -1;
  private disposed: boolean = false;
  private flushCount: number = 0;

  constructor(options: TerminalOutputAckOptions) {
    this.send = options.send;
    this.batchUnits = options.batchUnits !== undefined ? options.batchUnits : TERMINAL_OUTPUT_ACK_BATCH_UNITS;
    this.delayMs = options.delayMs !== undefined ? options.delayMs : TERMINAL_OUTPUT_ACK_DELAY_MS;
    this.isCurrent = options.isCurrent !== undefined ? options.isCurrent : null;
  }

  /** 收订阅流事件：subscribed 帧换 token，data 事件记欠账，其余事件忽略。 */
  handleEvent(event: Object): void {
    if (this.disposed) {
      return;
    }
    const map = asJsonMap(event);
    if (map === null) {
      return;
    }
    const type = map['type'];
    if (type === 'subscribed') {
      this.start(map);
      return;
    }
    if (type === 'data') {
      const chunk = map['chunk'];
      if (typeof chunk === 'string' && (chunk as string).length > 0) {
        this.oweUnits((chunk as string).length);
      }
    }
  }

  /** 记一笔欠账；没有 token 时不计。 */
  oweUnits(units: number): void {
    if (this.disposed || this.token === null || units <= 0) {
      return;
    }
    this.pendingUnits += units;
    if (this.pendingUnits >= this.batchUnits) {
      this.flush();
    } else {
      this.armFlush();
    }
  }

  /** 立即发出当前欠账（没有欠账或没有 token 时什么都不做）。 */
  flush(): void {
    this.cancelFlush();
    this.sendPending();
  }

  hasToken(): boolean {
    return this.token !== null;
  }

  getPendingUnits(): number {
    return this.pendingUnits;
  }

  getFlushCount(): number {
    return this.flushCount;
  }

  dispose(): void {
    this.disposed = true;
    this.cancelFlush();
    this.token = null;
    this.pendingUnits = 0;
  }

  private start(map: JsonMap): void {
    this.cancelFlush();
    this.pendingUnits = 0;
    const tokenValue = map['streamToken'];
    const echoed = map['outputAck'] === true;
    this.token = echoed && typeof tokenValue === 'string' && (tokenValue as string).length > 0
      ? tokenValue as string
      : null;
  }

  private armFlush(): void {
    if (this.flushTimer !== -1) {
      return;
    }
    this.flushTimer = setTimeout((): void => {
      this.flushTimer = -1;
      this.sendPending();
    }, this.delayMs);
  }

  private cancelFlush(): void {
    if (this.flushTimer !== -1) {
      clearTimeout(this.flushTimer);
      this.flushTimer = -1;
    }
  }

  private sendPending(): void {
    const token = this.token;
    const units = this.pendingUnits;
    if (this.disposed || token === null || units <= 0) {
      return;
    }
    if (this.isCurrent !== null && !this.isCurrent()) {
      this.pendingUnits = 0;
      return;
    }
    this.pendingUnits = 0;
    this.flushCount += 1;
    let request: Promise<void>;
    try {
      request = this.send(token, units);
    } catch (error) {
      this.restore(token, units);
      return;
    }
    request.then(
      (): void => {},
      (): void => {
        this.restore(token, units);
      }
    );
  }

  private restore(token: string, units: number): void {
    if (this.disposed || this.token !== token) {
      return;
    }
    this.pendingUnits += units;
    this.armFlush();
  }
}
