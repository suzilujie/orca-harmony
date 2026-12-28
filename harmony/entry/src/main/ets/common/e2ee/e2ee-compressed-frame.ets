/**
 * 主机端 → 鸿蒙端的压缩帧（compressed frame）解码，与主机端 paired-e2ee-compressed-frame.ts 对齐：
 * 首字节 0x7a、次字节载荷类型（1 文本 / 2 二进制）、4 字节小端原始字节数、其后一个完整 gzip 成员。
 * 首字节或载荷类型不符一律返回 null，交由调用方按普通二进制帧处理；
 * 原始长度超出主机上限、解压长度与声明不符、gzip 损坏或带多余字节都抛错。
 */

import { decodeUtf8 } from './e2ee-codec';
import { gunzipBounded } from './e2ee-gunzip';
import { PairedE2EEV2InflatedFrame } from './e2ee-v2-physical-channel';

export const COMPRESSED_FRAMES_CLIENT_CAPABILITY: string = 'transport.compressed-frames.v1';
export const COMPRESSED_FRAME_KIND: number = 0x7a;
export const COMPRESSED_FRAME_HEADER_BYTES: number = 6;
/** 主机只在原始内容不小于该字节数时才压缩，见主机端 COMPRESSED_FRAME_MIN_BYTES。 */
export const COMPRESSED_FRAME_MIN_BYTES: number = 1024;
/** 主机单帧上限的同值常量：REMOTE_RUNTIME_MAX_OUTBOUND_JSON_BYTES 与 _BINARY_FRAME_BYTES。 */
export const MAX_COMPRESSED_TEXT_BYTES: number = 4 * 1024 * 1024;
export const MAX_COMPRESSED_BINARY_BYTES: number = 8 * 1024 * 1024;
const PAYLOAD_KIND_TEXT: number = 1;
const PAYLOAD_KIND_BINARY: number = 2;

/** 帧头解析结果；gzipped 为原帧的子视图，不做拷贝。 */
export interface CompressedFrameHeader {
  payloadKind: 'text' | 'binary';
  inflatedByteLength: number;
  gzipped: Uint8Array;
}

/** 读压缩帧头：长度不足、类型字节不符或载荷类型未知都返回 null。 */
export function readCompressedFrameHeader(frame: Uint8Array): CompressedFrameHeader | null {
  if (frame.length < COMPRESSED_FRAME_HEADER_BYTES || frame[0] !== COMPRESSED_FRAME_KIND) {
    return null;
  }
  const kindByte = frame[1];
  let payloadKind: 'text' | 'binary';
  if (kindByte === PAYLOAD_KIND_TEXT) {
    payloadKind = 'text';
  } else if (kindByte === PAYLOAD_KIND_BINARY) {
    payloadKind = 'binary';
  } else {
    return null;
  }
  const inflatedByteLength = readUint32LE(frame, 2);
  const header: CompressedFrameHeader = {
    payloadKind: payloadKind,
    inflatedByteLength: inflatedByteLength,
    gzipped: frame.subarray(COMPRESSED_FRAME_HEADER_BYTES)
  };
  return header;
}

/** 解压压缩帧：不是压缩帧返回 null；损坏、超限或长度不符抛错。 */
export function inflateCompressedFrame(frame: Uint8Array): PairedE2EEV2InflatedFrame | null {
  const header = readCompressedFrameHeader(frame);
  if (header === null) {
    return null;
  }
  const maxBytes = header.payloadKind === 'text' ? MAX_COMPRESSED_TEXT_BYTES : MAX_COMPRESSED_BINARY_BYTES;
  if (header.inflatedByteLength > maxBytes) {
    throw new Error('Compressed frame claims ' + header.inflatedByteLength + ' bytes');
  }
  // 多留 1 字节给解压器：解压结果大于声明长度时由长度校验报错，而不是静默截断。
  const bytes = gunzipBounded(header.gzipped, header.inflatedByteLength + 1);
  if (bytes.length !== header.inflatedByteLength) {
    throw new Error('Compressed frame inflated to an unexpected length');
  }
  if (header.payloadKind === 'binary') {
    const binary: PairedE2EEV2InflatedFrame = { kind: 'binary', bytes: bytes };
    return binary;
  }
  const text: PairedE2EEV2InflatedFrame = { kind: 'text', text: decodeUtf8(bytes) };
  return text;
}

function readUint32LE(bytes: Uint8Array, offset: number): number {
  return (bytes[offset] | (bytes[offset + 1] << 8) | (bytes[offset + 2] << 16) | (bytes[offset + 3] << 24)) >>> 0;
}
