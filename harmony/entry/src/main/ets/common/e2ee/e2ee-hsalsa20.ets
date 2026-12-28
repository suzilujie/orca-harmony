/**
 * HSalsa20 盒前派生（NaCl crypto_box_beforenm）：主机端与移动端 e2ee.deriveSharedKey 使用
 * nacl.box.before(peerPublicKey, ourSecretKey)，即对 X25519 原始共享密钥做 HSalsa20（16 字节零 nonce）。
 * 只用于补齐 box.before 语义，不提供 Salsa20 流加解密或 legacy NaCl。
 */

const SIGMA_LENGTH = 16;
const KEY_LENGTH = 32;
const NONCE_LENGTH = 16;
const SALSA_SIGMA: Uint8Array = new Uint8Array([
  101, 120, 112, 97, 110, 100, 32, 51, 50, 45, 98, 121, 116, 101, 32, 107
]);
const ZERO_NONCE: Uint8Array = new Uint8Array(NONCE_LENGTH);

export function hsalsa20BoxBefore(scalarMultSharedSecret: Uint8Array): Uint8Array {
  return hsalsa20(scalarMultSharedSecret, ZERO_NONCE, SALSA_SIGMA);
}

function hsalsa20(key: Uint8Array, nonce: Uint8Array, sigma: Uint8Array): Uint8Array {
  if (key.length !== KEY_LENGTH) {
    throw new Error('Invalid HSalsa20 key length: ' + key.length);
  }
  if (nonce.length !== NONCE_LENGTH || sigma.length !== SIGMA_LENGTH) {
    throw new Error('Invalid HSalsa20 input length');
  }
  const x: number[] = [
    readUint32LE(sigma, 0), readUint32LE(key, 0), readUint32LE(key, 4), readUint32LE(key, 8),
    readUint32LE(key, 12), readUint32LE(sigma, 4), readUint32LE(nonce, 0), readUint32LE(nonce, 4),
    readUint32LE(nonce, 8), readUint32LE(nonce, 12), readUint32LE(sigma, 8), readUint32LE(key, 16),
    readUint32LE(key, 20), readUint32LE(key, 24), readUint32LE(key, 28), readUint32LE(sigma, 12)
  ];
  for (let round = 0; round < 20; round += 2) {
    salsaQuarterRound(x, 0, 4, 8, 12);
    salsaQuarterRound(x, 5, 9, 13, 1);
    salsaQuarterRound(x, 10, 14, 2, 6);
    salsaQuarterRound(x, 15, 3, 7, 11);
    salsaQuarterRound(x, 0, 1, 2, 3);
    salsaQuarterRound(x, 5, 6, 7, 4);
    salsaQuarterRound(x, 10, 11, 8, 9);
    salsaQuarterRound(x, 15, 12, 13, 14);
  }
  const out = new Uint8Array(KEY_LENGTH);
  writeUint32LE(out, 0, x[0]);
  writeUint32LE(out, 4, x[5]);
  writeUint32LE(out, 8, x[10]);
  writeUint32LE(out, 12, x[15]);
  writeUint32LE(out, 16, x[6]);
  writeUint32LE(out, 20, x[7]);
  writeUint32LE(out, 24, x[8]);
  writeUint32LE(out, 28, x[9]);
  return out;
}

function salsaQuarterRound(x: number[], a: number, b: number, c: number, d: number): void {
  x[b] = x[b] ^ rotl((x[a] + x[d]) | 0, 7);
  x[c] = x[c] ^ rotl((x[b] + x[a]) | 0, 9);
  x[d] = x[d] ^ rotl((x[c] + x[b]) | 0, 13);
  x[a] = x[a] ^ rotl((x[d] + x[c]) | 0, 18);
}

function rotl(value: number, shift: number): number {
  const v = value | 0;
  return (v << shift) | (v >>> (32 - shift));
}

function readUint32LE(bytes: Uint8Array, offset: number): number {
  return (bytes[offset] | (bytes[offset + 1] << 8) | (bytes[offset + 2] << 16) |
    (bytes[offset + 3] << 24)) | 0;
}

function writeUint32LE(bytes: Uint8Array, offset: number, value: number): void {
  bytes[offset] = value & 0xff;
  bytes[offset + 1] = (value >>> 8) & 0xff;
  bytes[offset + 2] = (value >>> 16) & 0xff;
  bytes[offset + 3] = (value >>> 24) & 0xff;
}
