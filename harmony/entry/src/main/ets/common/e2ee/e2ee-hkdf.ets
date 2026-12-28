import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { concatBytes } from './e2ee-bytes';
import { encodeUtf8 } from './e2ee-codec';

/**
 * E2EE v2 密钥派生：与主机端 paired-e2ee-v2-key-schedule.ts 对齐。
 * transcriptHash = SHA-256(transcript)；
 * salt = SHA-256("orca-mobile-e2ee/v2/salt\0" || clientNonce || desktopNonce)；
 * info = "orca-mobile-e2ee/v2/session\0" || transcriptHash；
 * 对 sharedSecret 做 HKDF-SHA256 展开 96 字节，依次切出两个方向密钥与 sessionId。
 */

export interface PairedE2EEV2KeySchedule {
  mobileToDesktopKey: Uint8Array;
  desktopToMobileKey: Uint8Array;
  sessionId: Uint8Array;
  transcriptHash: Uint8Array;
}

export interface PairedE2EEV2KeyScheduleArgs {
  sharedSecret: Uint8Array;
  transcript: Uint8Array;
  clientNonce: Uint8Array;
  desktopNonce: Uint8Array;
}

const SHA256_ALGORITHM = 'SHA256';
// createKdf 用完整算法名，HKDFSpec.algName 必须传 KDF 家族名 'HKDF'，否则框架报 401 get kdf paramsspec failed。
const HKDF_ALGORITHM = 'HKDF|SHA256';
const HKDF_SPEC_ALGORITHM = 'HKDF';
const SALT_LABEL = 'orca-mobile-e2ee/v2/salt\0';
const INFO_LABEL = 'orca-mobile-e2ee/v2/session\0';
const EXPANDED_KEY_LENGTH = 96;
const PART_KEY_LENGTH = 32;

export function derivePairedE2EEV2KeySchedule(args: PairedE2EEV2KeyScheduleArgs): PairedE2EEV2KeySchedule {
  requireLength(args.sharedSecret, PART_KEY_LENGTH, 'shared secret');
  requireLength(args.clientNonce, PART_KEY_LENGTH, 'client nonce');
  requireLength(args.desktopNonce, PART_KEY_LENGTH, 'desktop nonce');

  const transcriptHash = sha256(args.transcript);
  const saltInput = concatBytes([encodeUtf8(SALT_LABEL), args.clientNonce, args.desktopNonce]);
  const salt = sha256(saltInput);
  const info = concatBytes([encodeUtf8(INFO_LABEL), transcriptHash]);
  const expanded = hkdfSha256(args.sharedSecret, salt, info, EXPANDED_KEY_LENGTH);
  if (expanded.length < EXPANDED_KEY_LENGTH) {
    throw new Error(`Invalid HKDF output length: ${expanded.length}`);
  }
  return {
    mobileToDesktopKey: expanded.slice(0, PART_KEY_LENGTH),
    desktopToMobileKey: expanded.slice(PART_KEY_LENGTH, PART_KEY_LENGTH * 2),
    sessionId: expanded.slice(PART_KEY_LENGTH * 2, EXPANDED_KEY_LENGTH),
    transcriptHash: transcriptHash
  };
}

function sha256(bytes: Uint8Array): Uint8Array {
  const md = cryptoFramework.createMd(SHA256_ALGORITHM);
  const input: cryptoFramework.DataBlob = { data: bytes };
  md.updateSync(input);
  return md.digestSync().data;
}

function hkdfSha256(key: Uint8Array, salt: Uint8Array, info: Uint8Array, length: number): Uint8Array {
  const kdf = cryptoFramework.createKdf(HKDF_ALGORITHM);
  const spec: cryptoFramework.HKDFSpec = {
    algName: HKDF_SPEC_ALGORITHM,
    key: key,
    salt: salt,
    info: info,
    keySize: length
  };
  return kdf.generateSecretSync(spec).data;
}

function requireLength(bytes: Uint8Array, expected: number, label: string): void {
  if (bytes.length !== expected) {
    throw new Error(`Invalid ${label}: expected ${expected} bytes, got ${bytes.length}`);
  }
}
