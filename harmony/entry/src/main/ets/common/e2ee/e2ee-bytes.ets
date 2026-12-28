/**
 * 字节数组工具：与 orca 主机端 e2ee-byte-arrays.ts 对齐。
 */

export function concatBytes(parts: Uint8Array[]): Uint8Array {
  let total = 0;
  for (let i = 0; i < parts.length; i++) {
    total += parts[i].length;
  }
  const out = new Uint8Array(total);
  let offset = 0;
  for (let i = 0; i < parts.length; i++) {
    out.set(parts[i], offset);
    offset += parts[i].length;
  }
  return out;
}

/** 定长比较：长度不同直接返回 false，内容比较不做提前退出。 */
export function equalBytes(left: Uint8Array, right: Uint8Array): boolean {
  if (left.length !== right.length) {
    return false;
  }
  let difference = 0;
  for (let i = 0; i < left.length; i++) {
    difference |= left[i] ^ right[i];
  }
  return difference === 0;
}

/** 把 64 位计数器按大端写入 8 字节，对应 Node 端 writeUint64。 */
export function writeUint64BE(target: Uint8Array, offset: number, value: bigint): void {
  let remaining = value;
  for (let i = 7; i >= 0; i--) {
    target[offset + i] = Number(remaining & 0xffn);
    remaining >>= 8n;
  }
}

/** 把 32 位无符号整数按大端写入 4 字节。 */
export function writeUint32BE(target: Uint8Array, offset: number, value: number): void {
  target[offset] = (value >>> 24) & 0xff;
  target[offset + 1] = (value >>> 16) & 0xff;
  target[offset + 2] = (value >>> 8) & 0xff;
  target[offset + 3] = value & 0xff;
}

/** 返回 4 字节大端无符号整数，对应 Node 端 uint32。 */
export function uint32BE(value: number): Uint8Array {
  const out = new Uint8Array(4);
  writeUint32BE(out, 0, value);
  return out;
}
