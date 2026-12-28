import { decodeCanonicalBase64, decodeBase64, decodeUtf8, encodeBase64 } from './e2ee-codec';
import { randomBytes } from './e2ee-random';
import {
  derivePairedE2EESharedKey,
  generateX25519KeyPair,
  PairedE2EEKeyPair,
  publicKeyFromBase64,
  publicKeyToBase64
} from './e2ee-x25519';
import { openAes256Gcm, sealAes256Gcm } from './e2ee-aes-gcm';
import {
  derivePairedE2EEV2KeySchedule,
  PairedE2EEV2KeySchedule,
  PairedE2EEV2KeyScheduleArgs
} from './e2ee-hkdf';

/**
 * 鸿蒙端 E2EE 原语集合，对应主机端 PairedE2EEPrimitives（paired-e2ee-primitives.ts）。
 * 与 Node 版的差异：不提供 legacy NaCl（curve25519-xsalsa20-poly1305 文本/二进制）封装，
 * 只支持 E2EE v2 且协商 aes-256-gcm；X25519 与 AES-GCM 由系统加密框架完成。
 */
export interface PairedE2EEPrimitives {
  generateKeyPair: () => PairedE2EEKeyPair;
  deriveSharedKey: (ourSecretKey: Uint8Array, peerPublicKey: Uint8Array) => Uint8Array;
  randomBytes: (length: number) => Uint8Array;
  encodeBase64: (bytes: Uint8Array) => string;
  decodeBase64: (value: string) => Uint8Array;
  decodeCanonicalBase64: (value: string, maxEncodedCharacters?: number) => Uint8Array | null;
  decodeUtf8: (bytes: Uint8Array) => string;
  publicKeyFromBase64: (value: string) => Uint8Array;
  publicKeyToBase64: (key: Uint8Array) => string;
  sealAes256Gcm: (plaintext: Uint8Array, iv: Uint8Array, key: Uint8Array, aad: Uint8Array) => Uint8Array;
  openAes256Gcm: (frame: Uint8Array, iv: Uint8Array, key: Uint8Array, aad: Uint8Array) => Uint8Array | null;
  deriveV2KeySchedule: (args: PairedE2EEV2KeyScheduleArgs) => PairedE2EEV2KeySchedule;
}

export const HARMONY_PAIRED_E2EE_PRIMITIVES: PairedE2EEPrimitives = {
  generateKeyPair: generateX25519KeyPair,
  deriveSharedKey: derivePairedE2EESharedKey,
  randomBytes: randomBytes,
  encodeBase64: encodeBase64,
  decodeBase64: decodeBase64,
  decodeCanonicalBase64: decodeCanonicalBase64,
  decodeUtf8: decodeUtf8,
  publicKeyFromBase64: publicKeyFromBase64,
  publicKeyToBase64: publicKeyToBase64,
  sealAes256Gcm: sealAes256Gcm,
  openAes256Gcm: openAes256Gcm,
  deriveV2KeySchedule: derivePairedE2EEV2KeySchedule
};
