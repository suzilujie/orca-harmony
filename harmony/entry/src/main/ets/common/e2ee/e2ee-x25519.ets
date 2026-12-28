import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { decodeBase64, encodeBase64 } from './e2ee-codec';
import { hsalsa20BoxBefore } from './e2ee-hsalsa20';

/**
 * X25519 密钥生成、导入导出与共享密钥协商。
 * 与主机端 tweetnacl box.keyPair / box.before 对齐：公私钥均为 32 字节原始编码。
 * HarmonyOS 加密框架以 X.509 SPKI（公钥）/ PKCS#8（私钥）DER 交换 X25519 密钥，
 * 这里在 DER 与 32 字节原始密钥之间做定长转换。
 */

export interface PairedE2EEKeyPair {
  publicKey: Uint8Array;
  secretKey: Uint8Array;
}

const X25519_ALGORITHM = 'X25519';
const X25519_KEY_LENGTH = 32;
const MAX_PUBLIC_KEY_BASE64_LENGTH = 44;

// X.509 SubjectPublicKeyInfo 前缀：SEQUENCE { AlgorithmIdentifier(X25519) BIT STRING(32) }
const X25519_SPKI_HEADER: Uint8Array = new Uint8Array([
  0x30, 0x2a, 0x30, 0x05, 0x06, 0x03, 0x2b, 0x65, 0x6e, 0x03, 0x21, 0x00
]);

// PKCS#8 PrivateKeyInfo 前缀：SEQUENCE { version 0, AlgorithmIdentifier(X25519) OCTET STRING(32) }
const X25519_PKCS8_HEADER: Uint8Array = new Uint8Array([
  0x30, 0x2e, 0x02, 0x01, 0x00, 0x30, 0x05, 0x06, 0x03, 0x2b, 0x65, 0x6e, 0x04, 0x22, 0x04, 0x20
]);

/** 生成 X25519 密钥对；getEncoded 返回 DER，也可兼容框架直接返回 32 字节原始密钥的情况。 */
export function generateX25519KeyPair(): PairedE2EEKeyPair {
  const generator = cryptoFramework.createAsyKeyGenerator(X25519_ALGORITHM);
  const keyPair = generator.generateKeyPairSync();
  try {
    const publicKey = extractRawKey(keyPair.pubKey.getEncoded().data, X25519_SPKI_HEADER, 'public key');
    const secretKey = extractRawKey(keyPair.priKey.getEncoded().data, X25519_PKCS8_HEADER, 'secret key');
    return { publicKey: publicKey, secretKey: secretKey };
  } finally {
    // 原始字节已拷贝出来，及时清除框架私钥对象里的明文密钥。
    keyPair.priKey.clearMem();
  }
}

/** 计算 X25519 共享密钥，对应 nacl.box.before(peerPublicKey, ourSecretKey)。 */
export function deriveX25519SharedKey(ourSecretKey: Uint8Array, peerPublicKey: Uint8Array): Uint8Array {
  const priDer = wrapRawKey(X25519_PKCS8_HEADER, ourSecretKey, 'X25519 secret key');
  const pubDer = wrapRawKey(X25519_SPKI_HEADER, peerPublicKey, 'X25519 public key');
  const priBlob: cryptoFramework.DataBlob = { data: priDer };
  const pubBlob: cryptoFramework.DataBlob = { data: pubDer };
  const generator = cryptoFramework.createAsyKeyGenerator(X25519_ALGORITHM);
  // 分开导入公钥与私钥，避免框架校验两者是否成对；KeyPair 引用需保持到协商完成。
  const priPair = generator.convertKeySync(null, priBlob);
  const pubPair = generator.convertKeySync(pubBlob, null);
  try {
    const agreement = cryptoFramework.createKeyAgreement(X25519_ALGORITHM);
    const secret = agreement.generateSecretSync(priPair.priKey, pubPair.pubKey);
    if (secret.data.length !== X25519_KEY_LENGTH) {
      throw new Error(`Invalid shared secret length: ${secret.data.length}`);
    }
    return secret.data;
  } finally {
    priPair.priKey.clearMem();
  }
}

/**
 * 配对会话共享密钥，对应主机端 deriveSharedKey / 移动端 e2ee.deriveSharedKey：
 * nacl.box.before = HSalsa20(X25519 原始共享密钥)。E2EE v2 密钥派生必须使用本函数，
 * 不能用裸 X25519 输出（deriveX25519SharedKey 仅保留给 RFC 7748 校验）。
 */
export function derivePairedE2EESharedKey(ourSecretKey: Uint8Array, peerPublicKey: Uint8Array): Uint8Array {
  return hsalsa20BoxBefore(deriveX25519SharedKey(ourSecretKey, peerPublicKey));
}

/** 解码配对码里的主机公钥，校验编码长度上限与 32 字节长度，行为对齐主机端 publicKeyFromBase64。 */
export function publicKeyFromBase64(value: string): Uint8Array {
  if (value.length > MAX_PUBLIC_KEY_BASE64_LENGTH) {
    throw new Error('Invalid public key: encoded value is too large');
  }
  const key = decodeBase64(value);
  if (key.length !== X25519_KEY_LENGTH) {
    throw new Error(`Invalid public key: expected ${X25519_KEY_LENGTH} bytes, got ${key.length}`);
  }
  return key;
}

/** 公钥编码为标准带填充 Base64，对应主机端 publicKeyToBase64。 */
export function publicKeyToBase64(key: Uint8Array): string {
  return encodeBase64(key);
}

function wrapRawKey(header: Uint8Array, rawKey: Uint8Array, label: string): Uint8Array {
  if (rawKey.length !== X25519_KEY_LENGTH) {
    throw new Error(`Invalid ${label}: expected ${X25519_KEY_LENGTH} bytes, got ${rawKey.length}`);
  }
  const out = new Uint8Array(header.length + X25519_KEY_LENGTH);
  out.set(header, 0);
  out.set(rawKey, header.length);
  return out;
}

function extractRawKey(encoded: Uint8Array, header: Uint8Array, label: string): Uint8Array {
  if (encoded.length === X25519_KEY_LENGTH) {
    return encoded.slice();
  }
  if (encoded.length !== header.length + X25519_KEY_LENGTH) {
    throw new Error(`Unexpected ${label} encoding length: ${encoded.length}`);
  }
  for (let i = 0; i < header.length; i++) {
    if (encoded[i] !== header[i]) {
      throw new Error(`Unexpected ${label} encoding header`);
    }
  }
  return encoded.slice(header.length);
}
