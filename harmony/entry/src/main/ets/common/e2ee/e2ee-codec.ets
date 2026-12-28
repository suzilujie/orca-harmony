import { util } from '@kit.ArkTS';

/**
 * Base64 与 UTF-8 编解码：与主机端 paired-e2ee-node-primitives.ts 的编解码行为对齐。
 * Base64 固定使用标准字母表 + 填充（util.Type.BASIC），不使用 MIME 换行。
 */

const BASE64_HELPER: util.Base64Helper = new util.Base64Helper();
const TEXT_ENCODER: util.TextEncoder = util.TextEncoder.create();
const TEXT_DECODER: util.TextDecoder = util.TextDecoder.create('utf-8');

const BASE64_DECODE_TABLE: Int8Array = buildBase64DecodeTable();

function buildBase64DecodeTable(): Int8Array {
  const table = new Int8Array(128).fill(-1);
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  for (let i = 0; i < alphabet.length; i++) {
    table[alphabet.charCodeAt(i)] = i;
  }
  return table;
}

/** 标准带填充 Base64 编码；空数组返回空串。 */
export function encodeBase64(bytes: Uint8Array): string {
  if (bytes.length === 0) {
    return '';
  }
  return BASE64_HELPER.encodeToStringSync(bytes, util.Type.BASIC);
}

/** 标准 Base64 解码，输入不合法时由 Base64Helper 抛错。 */
export function decodeBase64(value: string): Uint8Array {
  if (value.length === 0) {
    return new Uint8Array(0);
  }
  return BASE64_HELPER.decodeSync(value, util.Type.BASIC);
}

/**
 * 只接受规范 Base64：长度为 4 的倍数、仅标准字母表、填充正确、填充位为 0、解码长度吻合。
 * 与 node 端 decodeNodeCanonicalBase64 逐条对应；不合法返回 null。
 */
export function decodeCanonicalBase64(value: string, maxEncodedCharacters?: number): Uint8Array | null {
  const len = value.length;
  if ((maxEncodedCharacters !== undefined && len > maxEncodedCharacters) || (len & 3) !== 0) {
    return null;
  }
  if (len === 0) {
    return new Uint8Array(0);
  }
  const padding = value.charCodeAt(len - 1) === 61 ? (value.charCodeAt(len - 2) === 61 ? 2 : 1) : 0;
  const dataLen = len - padding;
  for (let index = 0; index < dataLen; index++) {
    const code = value.charCodeAt(index);
    if (code >= 128 || BASE64_DECODE_TABLE[code] < 0) {
      return null;
    }
  }
  if (padding > 0) {
    const lastChar = value.charCodeAt(dataLen - 1);
    const lastSextet: number = BASE64_DECODE_TABLE[lastChar];
    if ((lastSextet & (padding === 2 ? 0x0f : 0x03)) !== 0) {
      return null;
    }
  }
  try {
    const bytes = BASE64_HELPER.decodeSync(value, util.Type.BASIC);
    return bytes.length === (len >> 2) * 3 - padding ? bytes : null;
  } catch (error) {
    return null;
  }
}

/** UTF-8 编码，对应 TextEncoder.encode。 */
export function encodeUtf8(value: string): Uint8Array {
  if (value.length === 0) {
    return new Uint8Array(0);
  }
  return TEXT_ENCODER.encodeInto(value);
}

/** UTF-8 解码，非法字节按替换字符处理，对应 Node 默认 TextDecoder。 */
export function decodeUtf8(bytes: Uint8Array): string {
  if (bytes.length === 0) {
    return '';
  }
  return TEXT_DECODER.decodeToString(bytes);
}
