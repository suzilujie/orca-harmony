/**
 * 终端流协议（terminal stream protocol）：与共享 src/shared/terminal/stream/terminal-stream-protocol.ts 对齐。
 * 一帧 = 16 字节头（0x74、版本 1、opcode、flags、streamId 小端 uint32、seq 高低 32 位小端 uint64）+ 负载。
 * 主机会在手机订阅 terminal.subscribe 后，经密封二进制通道连续下发这些帧；文本负载直接 UTF-8，元数据帧为 JSON。
 */

import { decodeUtf8, encodeUtf8 } from '../e2ee/e2ee-codec';

export const TERMINAL_STREAM_KIND: number = 0x74;
export const TERMINAL_STREAM_VERSION: number = 1;
export const TERMINAL_STREAM_HEADER_BYTES: number = 16;
export const TERMINAL_STREAM_JSON_MAX_BYTES: number = 8 * 1024 * 1024;

export const TERMINAL_OPCODE_OUTPUT: number = 1;
export const TERMINAL_OPCODE_SNAPSHOT_START: number = 2;
export const TERMINAL_OPCODE_SNAPSHOT_CHUNK: number = 3;
export const TERMINAL_OPCODE_SNAPSHOT_END: number = 4;
export const TERMINAL_OPCODE_RESIZED: number = 5;
export const TERMINAL_OPCODE_ERROR: number = 6;
export const TERMINAL_OPCODE_INPUT: number = 7;
export const TERMINAL_OPCODE_RESIZE: number = 8;
export const TERMINAL_OPCODE_SUBSCRIBE: number = 9;
export const TERMINAL_OPCODE_UNSUBSCRIBE: number = 10;
export const TERMINAL_OPCODE_SNAPSHOT_REQUEST: number = 11;
export const TERMINAL_OPCODE_METADATA: number = 12;
export const TERMINAL_OPCODE_ACK: number = 13;
export const TERMINAL_OPCODE_CLAIM_VIEWPORT: number = 14;
export const TERMINAL_OPCODE_OUTPUT_SPAN: number = 15;
export const TERMINAL_OPCODE_SET_OUTPUT_PAUSED: number = 16;
export const TERMINAL_OPCODE_WRITE_UNAVAILABLE: number = 17;
export const TERMINAL_OPCODE_INPUT_ACK: number = 18;
export const TERMINAL_OPCODE_PAUSED_OUTPUT_DROPPED: number = 19;
export const TERMINAL_OPCODE_SET_OUTPUT_CADENCE: number = 20;
const TERMINAL_OPCODE_MAX: number = TERMINAL_OPCODE_SET_OUTPUT_CADENCE;

export interface TerminalStreamFrame {
  opcode: number;
  streamId: number;
  seq: number;
  flags: number;
  payload: Uint8Array;
}

/** 按共享协议编码一帧；客户端主要用于测试与后续上行帧（如 SetOutputPaused）。 */
export function encodeTerminalStreamFrame(frame: TerminalStreamFrame): Uint8Array {
  const payload = frame.payload;
  const out = new Uint8Array(TERMINAL_STREAM_HEADER_BYTES + payload.length);
  out[0] = TERMINAL_STREAM_KIND;
  out[1] = TERMINAL_STREAM_VERSION;
  out[2] = frame.opcode & 0xff;
  out[3] = frame.flags & 0xff;
  writeUint32LE(out, 4, frame.streamId >>> 0);
  const seq = Math.max(0, Math.floor(frame.seq));
  writeUint32LE(out, 8, Math.floor(seq / 0x100000000));
  writeUint32LE(out, 12, seq >>> 0);
  if (payload.length > 0) {
    out.set(payload, TERMINAL_STREAM_HEADER_BYTES);
  }
  return out;
}

/** 解码终端流帧；长度不足、类型或版本不符、opcode 未知都返回 null（交由调用方按其它二进制帧处理）。 */
export function decodeTerminalStreamFrame(bytes: Uint8Array): TerminalStreamFrame | null {
  if (bytes.length < TERMINAL_STREAM_HEADER_BYTES) {
    return null;
  }
  if (bytes[0] !== TERMINAL_STREAM_KIND || bytes[1] !== TERMINAL_STREAM_VERSION) {
    return null;
  }
  const opcode = bytes[2];
  if (!isTerminalStreamOpcode(opcode)) {
    return null;
  }
  const frame: TerminalStreamFrame = {
    opcode: opcode,
    streamId: readUint32LE(bytes, 4),
    seq: readUint32LE(bytes, 8) * 0x100000000 + readUint32LE(bytes, 12),
    flags: bytes[3],
    payload: bytes.subarray(TERMINAL_STREAM_HEADER_BYTES)
  };
  return frame;
}

/** 帧头里的 streamId；不是终端流帧（首两字节或长度不符）返回 null。 */
export function readTerminalStreamFrameId(bytes: Uint8Array): number | null {
  if (bytes.length < TERMINAL_STREAM_HEADER_BYTES) {
    return null;
  }
  if (bytes[0] !== TERMINAL_STREAM_KIND || bytes[1] !== TERMINAL_STREAM_VERSION) {
    return null;
  }
  return readUint32LE(bytes, 4);
}

/** JSON 元数据帧负载。 */
export function encodeTerminalStreamJson(value: Object): Uint8Array {
  return encodeUtf8(JSON.stringify(value));
}

/** JSON 负载解码：超过上限或解析失败返回 null。 */
export function decodeTerminalStreamJson(payload: Uint8Array): Object | null {
  if (payload.length > TERMINAL_STREAM_JSON_MAX_BYTES) {
    return null;
  }
  try {
    const parsed = JSON.parse(decodeUtf8(payload)) as Object | null;
    return parsed !== undefined ? parsed : null;
  } catch (error) {
    return null;
  }
}

/** 文本负载解码（UTF-8）。 */
export function decodeTerminalStreamText(payload: Uint8Array): string {
  return decodeUtf8(payload);
}

/** 文本负载编码（UTF-8）。 */
export function encodeTerminalStreamText(value: string): Uint8Array {
  return encodeUtf8(value);
}

function isTerminalStreamOpcode(value: number): boolean {
  return value >= TERMINAL_OPCODE_OUTPUT && value <= TERMINAL_OPCODE_MAX;
}

function writeUint32LE(target: Uint8Array, offset: number, value: number): void {
  target[offset] = value & 0xff;
  target[offset + 1] = (value >>> 8) & 0xff;
  target[offset + 2] = (value >>> 16) & 0xff;
  target[offset + 3] = (value >>> 24) & 0xff;
}

function readUint32LE(bytes: Uint8Array, offset: number): number {
  return (bytes[offset] | (bytes[offset + 1] << 8) | (bytes[offset + 2] << 16) | (bytes[offset + 3] << 24)) >>> 0;
}
