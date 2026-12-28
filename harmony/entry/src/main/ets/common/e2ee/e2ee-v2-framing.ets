import { equalBytes, writeUint64BE } from './e2ee-bytes';
import { AES_GCM_IV_LENGTH, AES_GCM_TAG_LENGTH, openAes256Gcm, sealAes256Gcm } from './e2ee-aes-gcm';

/**
 * E2EE v2 帧封解：与主机端 mobile-e2ee-v2-framing.ts 的 aes-256-gcm 分支对齐。
 * 帧头 42 字节 = sessionId(32) || 方向(1) || 负载类型(1) || 帧计数(8, 大端)，
 * GCM 模式下帧头作为 AAD，IV(12) = sessionId 前 2 字节 || 版本 2 || (方向<<1 | 负载类型) || 计数(8)。
 * 鸿蒙加密框架不提供 XSalsa20-Poly1305，客户端只协商 aes-256-gcm。
 */

export type MobileE2EEDirection = 'mobile-to-desktop' | 'desktop-to-mobile';
export type MobileE2EEPayloadKind = 'text' | 'binary';
export type MobileE2EEV2Cipher = 'xsalsa20-poly1305' | 'aes-256-gcm';

export interface MobileE2EEV2SealArgs {
  payload: Uint8Array;
  key: Uint8Array;
  sessionId: Uint8Array;
  direction: MobileE2EEDirection;
  payloadKind: MobileE2EEPayloadKind;
  counter: bigint;
  cipher?: MobileE2EEV2Cipher;
}

export interface MobileE2EEV2OpenArgs {
  frame: Uint8Array;
  key: Uint8Array;
  sessionId: Uint8Array;
  direction: MobileE2EEDirection;
  payloadKind: MobileE2EEPayloadKind;
  expectedCounter: bigint;
  cipher?: MobileE2EEV2Cipher;
}

interface FrameHeaderInput {
  sessionId: Uint8Array;
  direction: MobileE2EEDirection;
  payloadKind: MobileE2EEPayloadKind;
  counter: bigint;
}

const SESSION_ID_LENGTH = 32;
const HEADER_LENGTH = SESSION_ID_LENGTH + 1 + 1 + 8;
const KEY_LENGTH = 32;
const FRAME_VERSION = 2;
const MAX_COUNTER = (1n << 64n) - 1n;
const AES_GCM_CIPHER: MobileE2EEV2Cipher = 'aes-256-gcm';
const MIN_AES_GCM_FRAME_LENGTH = AES_GCM_IV_LENGTH + AES_GCM_TAG_LENGTH;

/** 鸿蒙端可向主机提供的 cipher 列表，主机从中选定 aes-256-gcm。 */
export function supportedMobileE2EEV2Ciphers(): MobileE2EEV2Cipher[] {
  return ['aes-256-gcm'];
}

export function sealMobileE2EEV2Frame(args: MobileE2EEV2SealArgs): Uint8Array {
  validateFrameInputs(args.key, args.sessionId, args.counter);
  requireAesGcm(args.cipher);
  const header: FrameHeaderInput = {
    sessionId: args.sessionId,
    direction: args.direction,
    payloadKind: args.payloadKind,
    counter: args.counter
  };
  // 帧头整体作为 AAD，负载不被复制到额外缓冲。
  return sealAes256Gcm(args.payload, encodeAesGcmIv(header), args.key, encodeHeader(header));
}

export function openMobileE2EEV2Frame(args: MobileE2EEV2OpenArgs): Uint8Array | null {
  validateFrameInputs(args.key, args.sessionId, args.expectedCounter);
  requireAesGcm(args.cipher);
  if (args.frame.length < MIN_AES_GCM_FRAME_LENGTH) {
    return null;
  }
  const header: FrameHeaderInput = {
    sessionId: args.sessionId,
    direction: args.direction,
    payloadKind: args.payloadKind,
    counter: args.expectedCounter
  };
  const iv = encodeAesGcmIv(header);
  if (!equalBytes(args.frame.subarray(0, AES_GCM_IV_LENGTH), iv)) {
    return null;
  }
  return openAes256Gcm(args.frame, iv, args.key, encodeHeader(header));
}

function requireAesGcm(cipher: MobileE2EEV2Cipher | undefined): void {
  if (cipher !== AES_GCM_CIPHER) {
    throw new Error('XSalsa20-Poly1305 is not supported on HarmonyOS; negotiate aes-256-gcm');
  }
}

/** IV 前 4 字节由会话与帧元数据决定，后 8 字节为单调递增计数，保证 96 位 IV 不重复。 */
function encodeAesGcmIv(header: FrameHeaderInput): Uint8Array {
  const iv = new Uint8Array(AES_GCM_IV_LENGTH);
  iv[0] = header.sessionId[0];
  iv[1] = header.sessionId[1];
  iv[2] = FRAME_VERSION;
  iv[3] = (directionByte(header.direction) << 1) | payloadKindByte(header.payloadKind);
  writeUint64BE(iv, 4, header.counter);
  return iv;
}

function encodeHeader(header: FrameHeaderInput): Uint8Array {
  const out = new Uint8Array(HEADER_LENGTH);
  out.set(header.sessionId, 0);
  out[SESSION_ID_LENGTH] = directionByte(header.direction);
  out[SESSION_ID_LENGTH + 1] = payloadKindByte(header.payloadKind);
  writeUint64BE(out, SESSION_ID_LENGTH + 2, header.counter);
  return out;
}

function directionByte(direction: MobileE2EEDirection): number {
  return direction === 'mobile-to-desktop' ? 0 : 1;
}

function payloadKindByte(kind: MobileE2EEPayloadKind): number {
  return kind === 'text' ? 0 : 1;
}

function validateFrameInputs(key: Uint8Array, sessionId: Uint8Array, counter: bigint): void {
  if (key.length !== KEY_LENGTH) {
    throw new Error(`Invalid E2EE v2 key length: ${key.length}`);
  }
  if (sessionId.length !== SESSION_ID_LENGTH) {
    throw new Error(`Invalid E2EE v2 session ID length: ${sessionId.length}`);
  }
  if (counter < 0n || counter > MAX_COUNTER) {
    throw new Error(`Invalid E2EE v2 counter: ${counter}`);
  }
}
