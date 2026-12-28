import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { equalBytes } from './e2ee-bytes';

/**
 * AES-256-GCM AEAD：与主机端 sealNodeAes256Gcm / openNodeAes256Gcm 线格式一致。
 * 帧布局：[12 字节 IV][16 字节认证标签][密文]，AAD 为 E2EE v2 的 42 字节帧头。
 */

export const AES_GCM_IV_LENGTH = 12;
export const AES_GCM_TAG_LENGTH = 16;

const AES_GCM_KEY_LENGTH = 32;
const AES_GCM_KEY_ALGORITHM = 'AES256';
const AES_GCM_TRANSFORMATION = 'AES256|GCM|NoPadding';
const GCM_PARAMS_ALG_NAME = 'GcmParamsSpec';

/** 加密并拼装帧；空明文也返回仅含 IV 与标签的 28 字节帧。 */
export function sealAes256Gcm(plaintext: Uint8Array, iv: Uint8Array, key: Uint8Array, aad: Uint8Array): Uint8Array {
  if (iv.length !== AES_GCM_IV_LENGTH) {
    throw new Error(`Invalid AES-256-GCM IV length: ${iv.length}`);
  }
  const symKey = importAes256Key(key);
  try {
    const cipher = cryptoFramework.createCipher(AES_GCM_TRANSFORMATION);
    cipher.initSync(cryptoFramework.CryptoMode.ENCRYPT_MODE, symKey, buildGcmParams(iv, aad, new Uint8Array(AES_GCM_TAG_LENGTH)));
    // 实测框架只在 update 路径把 AAD 计入标签：空明文也先喂一次空 update，再 doFinalSync(null) 取标签。
    if (plaintext.length === 0) {
      const emptyBlob: cryptoFramework.DataBlob = { data: new Uint8Array(0) };
      cipher.updateSync(emptyBlob);
    }
    // 框架输出为 密文 || 16 字节标签；空明文时按文档传 null，返回的即标签。
    const input: cryptoFramework.DataBlob = { data: plaintext };
    const output: cryptoFramework.DataBlob = cipher.doFinalSync(plaintext.length === 0 ? null : input);
    const combined = output.data;
    if (combined.length < AES_GCM_TAG_LENGTH) {
      throw new Error(`Unexpected AES-256-GCM output length: ${combined.length}`);
    }
    const ciphertextLength = combined.length - AES_GCM_TAG_LENGTH;
    const frame = new Uint8Array(AES_GCM_IV_LENGTH + AES_GCM_TAG_LENGTH + ciphertextLength);
    frame.set(iv, 0);
    frame.set(combined.subarray(ciphertextLength), AES_GCM_IV_LENGTH);
    frame.set(combined.subarray(0, ciphertextLength), AES_GCM_IV_LENGTH + AES_GCM_TAG_LENGTH);
    return frame;
  } finally {
    symKey.clearMem();
  }
}

/**
 * 校验并解密帧；任何格式、IV 前缀或认证标签失败都返回 null，对应 openNodeAes256Gcm。
 * 帧首 12 字节必须等于调用方传入的 IV（帧头绑定的 counter/nonce 派生结果）。
 */
export function openAes256Gcm(frame: Uint8Array, iv: Uint8Array, key: Uint8Array, aad: Uint8Array): Uint8Array | null {
  if (iv.length !== AES_GCM_IV_LENGTH || frame.length < AES_GCM_IV_LENGTH + AES_GCM_TAG_LENGTH) {
    return null;
  }
  if (!equalBytes(frame.subarray(0, AES_GCM_IV_LENGTH), iv)) {
    return null;
  }
  const tag = frame.subarray(AES_GCM_IV_LENGTH, AES_GCM_IV_LENGTH + AES_GCM_TAG_LENGTH);
  const ciphertext = frame.subarray(AES_GCM_IV_LENGTH + AES_GCM_TAG_LENGTH);
  let symKey: cryptoFramework.SymKey | null = null;
  try {
    symKey = importAes256Key(key);
    const cipher = cryptoFramework.createCipher(AES_GCM_TRANSFORMATION);
    cipher.initSync(cryptoFramework.CryptoMode.DECRYPT_MODE, symKey, buildGcmParams(iv, aad, tag));
    // 与加密同理：空密文先喂一次空 update 让 AAD 进入校验，再 doFinalSync(null) 校验标签。
    if (ciphertext.length === 0) {
      const emptyBlob: cryptoFramework.DataBlob = { data: new Uint8Array(0) };
      cipher.updateSync(emptyBlob);
    }
    // 空密文时按文档传 null，框架仍校验标签：标签错误会抛异常，成功则返回 null。
    const input: cryptoFramework.DataBlob = { data: ciphertext };
    const output: cryptoFramework.DataBlob | null = cipher.doFinalSync(ciphertext.length === 0 ? null : input);
    if (output === null) {
      return new Uint8Array(0);
    }
    return output.data.slice();
  } catch (error) {
    return null;
  } finally {
    if (symKey !== null) {
      symKey.clearMem();
    }
  }
}

function importAes256Key(key: Uint8Array): cryptoFramework.SymKey {
  if (key.length !== AES_GCM_KEY_LENGTH) {
    throw new Error(`Invalid AES-256-GCM key length: ${key.length}`);
  }
  const keyBlob: cryptoFramework.DataBlob = { data: key };
  return cryptoFramework.createSymKeyGenerator(AES_GCM_KEY_ALGORITHM).convertKeySync(keyBlob);
}

function buildGcmParams(iv: Uint8Array, aad: Uint8Array, authTag: Uint8Array): cryptoFramework.GcmParamsSpec {
  const ivBlob: cryptoFramework.DataBlob = { data: iv };
  const aadBlob: cryptoFramework.DataBlob = { data: aad };
  const tagBlob: cryptoFramework.DataBlob = { data: authTag };
  const params: cryptoFramework.GcmParamsSpec = {
    algName: GCM_PARAMS_ALG_NAME,
    iv: ivBlob,
    aad: aadBlob,
    authTag: tagBlob
  };
  return params;
}
