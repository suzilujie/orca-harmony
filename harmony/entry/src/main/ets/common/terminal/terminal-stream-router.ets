/**
 * 终端流路由器（terminal stream router）：按 streamId 分发二进制终端流帧并拼装快照。
 * 规则对齐移动端 rpc-client-terminal-binary-frame.ts 与 rpc-client-terminal-stream-router.ts：
 * Output 转 data；SnapshotStart/Chunk/End 拼成 scrollback 或 resized；Resized、Metadata、Error 原样转事件；
 * OutputSpan 带 data 文本时转 data，不带则按不可读帧报一次错误；未知 opcode 每个流只报一次错误。
 */

import {
  TERMINAL_OPCODE_ERROR,
  TERMINAL_OPCODE_METADATA,
  TERMINAL_OPCODE_OUTPUT,
  TERMINAL_OPCODE_OUTPUT_SPAN,
  TERMINAL_OPCODE_RESIZED,
  TERMINAL_OPCODE_SNAPSHOT_CHUNK,
  TERMINAL_OPCODE_SNAPSHOT_END,
  TERMINAL_OPCODE_SNAPSHOT_START,
  TerminalStreamFrame,
  decodeTerminalStreamFrame,
  decodeTerminalStreamJson,
  decodeTerminalStreamText,
  readTerminalStreamFrameId
} from './terminal-stream-protocol';

export type TerminalStreamFields = Record<string, Object | null>;

export type TerminalStreamListener = (event: TerminalStreamEvent) => void;

/** 路由器产出的事件；fields 保留帧里的完整元数据。 */
export interface TerminalStreamEvent {
  type: string;
  streamId: number;
  chunk?: string;
  serialized?: string;
  lines?: string[];
  truncated?: boolean;
  cols?: number;
  rows?: number;
  cwd?: string;
  message?: string;
  fields?: TerminalStreamFields;
}

interface SnapshotState {
  meta: TerminalStreamFields;
  chunks: string[];
}

export class TerminalStreamRouter {
  private readonly listeners: Map<number, TerminalStreamListener> = new Map();
  private readonly snapshots: Map<number, SnapshotState> = new Map();
  private readonly unreadableReported: Set<number> = new Set();

  /** 为某个终端流注册监听；重复注册覆盖旧监听并清空快照与不可读标记。 */
  register(streamId: number, listener: TerminalStreamListener): void {
    this.listeners.set(streamId, listener);
    this.snapshots.delete(streamId);
    this.unreadableReported.delete(streamId);
  }

  unregister(streamId: number): void {
    this.listeners.delete(streamId);
    this.snapshots.delete(streamId);
    this.unreadableReported.delete(streamId);
  }

  hasListener(streamId: number): boolean {
    return this.listeners.has(streamId);
  }

  /** 处理一帧二进制负载；不是终端流帧或没有监听者时静默忽略。 */
  handle(bytes: Uint8Array): void {
    const frame = decodeTerminalStreamFrame(bytes);
    if (frame === null) {
      const streamId = readTerminalStreamFrameId(bytes);
      if (streamId !== null) {
        this.reportUnreadable(streamId, bytes.length > 2 ? bytes[2] : 0);
      }
      return;
    }
    const listener = this.listeners.get(frame.streamId);
    if (listener === undefined) {
      return;
    }
    this.dispatch(frame, listener);
  }

  private dispatch(frame: TerminalStreamFrame, listener: TerminalStreamListener): void {
    const streamId = frame.streamId;
    if (frame.opcode === TERMINAL_OPCODE_OUTPUT) {
      listener(buildChunkEvent('data', streamId, decodeTerminalStreamText(frame.payload)));
      return;
    }
    if (frame.opcode === TERMINAL_OPCODE_SNAPSHOT_START) {
      this.startSnapshot(streamId, frame.payload);
      return;
    }
    if (frame.opcode === TERMINAL_OPCODE_SNAPSHOT_CHUNK) {
      this.appendSnapshotChunk(streamId, decodeTerminalStreamText(frame.payload));
      return;
    }
    if (frame.opcode === TERMINAL_OPCODE_SNAPSHOT_END) {
      this.finishSnapshot(streamId, listener);
      return;
    }
    if (frame.opcode === TERMINAL_OPCODE_ERROR) {
      listener({
        type: 'error',
        streamId: streamId,
        message: decodeTerminalStreamText(frame.payload)
      });
      return;
    }
    if (frame.opcode === TERMINAL_OPCODE_OUTPUT_SPAN) {
      const fields = asFields(decodeTerminalStreamJson(frame.payload));
      const data = fields === null ? null : readString(fields, 'data');
      if (data !== null) {
        listener(buildChunkEvent('data', streamId, data));
      } else {
        this.reportUnreadable(streamId, frame.opcode);
      }
      return;
    }
    this.dispatchMetadata(frame, listener);
  }

  private dispatchMetadata(frame: TerminalStreamFrame, listener: TerminalStreamListener): void {
    const streamId = frame.streamId;
    if (frame.opcode !== TERMINAL_OPCODE_RESIZED && frame.opcode !== TERMINAL_OPCODE_METADATA) {
      this.reportUnreadable(streamId, frame.opcode);
      return;
    }
    const fields = asFields(decodeTerminalStreamJson(frame.payload));
    if (fields === null) {
      this.reportUnreadable(streamId, frame.opcode);
      return;
    }
    const event: TerminalStreamEvent = {
      type: frame.opcode === TERMINAL_OPCODE_RESIZED ? 'resized' : 'metadata',
      streamId: streamId,
      fields: fields
    };
    copyNumberField(fields, 'cols', event);
    copyNumberField(fields, 'rows', event);
    const cwd = readString(fields, 'cwd');
    if (cwd !== null) {
      event.cwd = cwd;
    }
    const message = readString(fields, 'message');
    if (message !== null) {
      event.message = message;
    }
    listener(event);
  }

  private startSnapshot(streamId: number, payload: Uint8Array): void {
    const fields = asFields(decodeTerminalStreamJson(payload));
    if (fields === null) {
      this.reportUnreadable(streamId, TERMINAL_OPCODE_SNAPSHOT_START);
      return;
    }
    this.snapshots.set(streamId, { meta: fields, chunks: [] });
  }

  private appendSnapshotChunk(streamId: number, chunk: string): void {
    const snapshot = this.snapshots.get(streamId);
    if (snapshot !== undefined) {
      snapshot.chunks.push(chunk);
    }
  }

  private finishSnapshot(streamId: number, listener: TerminalStreamListener): void {
    const snapshot = this.snapshots.get(streamId);
    if (snapshot === undefined) {
      return;
    }
    this.snapshots.delete(streamId);
    const type = readString(snapshot.meta, 'kind') === 'resized' ? 'resized' : 'scrollback';
    const event: TerminalStreamEvent = {
      type: type,
      streamId: streamId,
      serialized: snapshot.chunks.join(''),
      fields: snapshot.meta
    };
    copyNumberField(snapshot.meta, 'cols', event);
    copyNumberField(snapshot.meta, 'rows', event);
    const cwd = readString(snapshot.meta, 'cwd');
    if (cwd !== null) {
      event.cwd = cwd;
    }
    const truncated = readBoolean(snapshot.meta, 'truncated');
    if (truncated !== null) {
      event.truncated = truncated;
    }
    const lines = readStringArray(snapshot.meta, 'lines');
    if (lines !== null) {
      event.lines = lines;
    }
    listener(event);
  }

  private reportUnreadable(streamId: number, opcode: number): void {
    const listener = this.listeners.get(streamId);
    if (listener === undefined || this.unreadableReported.has(streamId)) {
      return;
    }
    this.unreadableReported.add(streamId);
    listener({
      type: 'error',
      streamId: streamId,
      message: 'Unsupported terminal stream frame (opcode ' + opcode + ')'
    });
  }
}

function buildChunkEvent(type: string, streamId: number, chunk: string): TerminalStreamEvent {
  return { type: type, streamId: streamId, chunk: chunk };
}

function asFields(value: Object | null): TerminalStreamFields | null {
  if (value === null || typeof value !== 'object' || Array.isArray(value)) {
    return null;
  }
  return value as TerminalStreamFields;
}

function readString(fields: TerminalStreamFields, key: string): string | null {
  const value = fields[key];
  return typeof value === 'string' ? value as string : null;
}

function readNumber(fields: TerminalStreamFields, key: string): number | null {
  const value = fields[key];
  return typeof value === 'number' && Number.isFinite(value as number) ? value as number : null;
}

function readBoolean(fields: TerminalStreamFields, key: string): boolean | null {
  const value = fields[key];
  return typeof value === 'boolean' ? value as boolean : null;
}

function copyNumberField(fields: TerminalStreamFields, key: string, target: TerminalStreamEvent): void {
  const value = readNumber(fields, key);
  if (value === null) {
    return;
  }
  if (key === 'cols') {
    target.cols = value;
  } else {
    target.rows = value;
  }
}

function readStringArray(fields: TerminalStreamFields, key: string): string[] | null {
  const value = fields[key];
  if (!Array.isArray(value)) {
    return null;
  }
  const list = value as Object[];
  const out: string[] = [];
  for (let i = 0; i < list.length; i++) {
    const item = list[i];
    if (typeof item !== 'string') {
      return null;
    }
    out.push(item as string);
  }
  return out;
}
