/**
 * DEFLATE（RFC 1951）解码基础件：LSB 位读取器、有输出上限的缓冲区、规范 Huffman 表。
 * 解码按逐位查表写法实现，与主机端 fflate 的解压结果对齐；全程同步，不阻塞 E2EE 物理信道的帧顺序。
 */

export const MAX_HUFFMAN_BITS: number = 15;

/** RFC 1951 的长度码基准值（符号 257..285）与附加位。 */
export const LENGTH_BASE: number[] = [
  3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258
];
export const LENGTH_EXTRA: number[] = [
  0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0
];

/** RFC 1951 的距离码基准值与附加位（符号 0..29）。 */
export const DIST_BASE: number[] = [
  1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097,
  6145, 8193, 12289, 16385, 24577
];
export const DIST_EXTRA: number[] = [
  0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13
];

/** 动态块里码长码表的传输顺序。 */
export const CODE_LENGTH_ORDER: number[] = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15];

/** 按 LSB 顺序读位的读取器；位缓冲最多留 7 位，位运算始终在 32 位内。 */
export class DeflateBitReader {
  private readonly data: Uint8Array;
  private bytePos: number;
  private bitBuffer: number = 0;
  private bitCount: number = 0;

  constructor(data: Uint8Array, offset: number) {
    this.data = data;
    this.bytePos = offset;
  }

  bits(count: number): number {
    if (count === 0) {
      return 0;
    }
    let value = this.bitBuffer;
    let have = this.bitCount;
    while (have < count) {
      if (this.bytePos >= this.data.length) {
        throw new Error('Gzip stream truncated');
      }
      value |= this.data[this.bytePos] << have;
      this.bytePos += 1;
      have += 8;
    }
    this.bitBuffer = value >>> count;
    this.bitCount = have - count;
    return value & ((1 << count) - 1);
  }

  alignToByte(): void {
    this.bitBuffer = 0;
    this.bitCount = 0;
  }

  /** 当前字节位置；调用前先 alignToByte。 */
  position(): number {
    return this.bytePos;
  }

  /** 从当前字节位置起取 count 字节，不移动游标。 */
  peekBytes(offset: number, count: number): Uint8Array {
    const start = this.bytePos + offset;
    if (start + count > this.data.length) {
      throw new Error('Gzip stream truncated');
    }
    return this.data.subarray(start, start + count);
  }

  skip(bytes: number): void {
    this.bytePos += bytes;
  }
}

/** 有上限的可增长输出缓冲；写入超过上限立即抛错，防止压缩炸弹撑爆内存。 */
export class BoundedOutput {
  private readonly limit: number;
  private buffer: Uint8Array;
  private length: number = 0;

  constructor(limit: number) {
    this.limit = limit;
    const initial = Math.min(Math.max(limit, 64), 4096);
    this.buffer = new Uint8Array(initial);
  }

  size(): number {
    return this.length;
  }

  push(byte: number): void {
    this.ensureCapacity(1);
    this.buffer[this.length] = byte;
    this.length += 1;
  }

  appendSource(source: Uint8Array, offset: number, count: number): void {
    this.ensureCapacity(count);
    this.buffer.set(source.subarray(offset, offset + count), this.length);
    this.length += count;
  }

  /** LZ77 回引复制；距离小于长度时逐字节复制，支持重叠区间。 */
  copyBack(distance: number, count: number): void {
    if (distance > this.length) {
      throw new Error('DEFLATE distance beyond output');
    }
    this.ensureCapacity(count);
    for (let i = 0; i < count; i++) {
      this.buffer[this.length] = this.buffer[this.length - distance];
      this.length += 1;
    }
  }

  /** 返回长度精确吻合的有效字节副本。 */
  finish(): Uint8Array {
    return this.buffer.slice(0, this.length);
  }

  private ensureCapacity(extra: number): void {
    const needed = this.length + extra;
    if (needed > this.limit) {
      throw new Error('Gzip stream exceeds output limit');
    }
    if (needed <= this.buffer.length) {
      return;
    }
    let capacity = this.buffer.length * 2;
    while (capacity < needed) {
      capacity *= 2;
    }
    if (capacity > this.limit) {
      capacity = this.limit;
    }
    const next = new Uint8Array(capacity);
    next.set(this.buffer.subarray(0, this.length));
    this.buffer = next;
  }
}

/** 规范 Huffman 表：counts[len] 为各码长码字数，symbols 按码长与符号序排列。 */
export class HuffmanTable {
  private readonly counts: Int32Array;
  private readonly symbols: Int32Array;

  constructor(counts: Int32Array, symbols: Int32Array) {
    this.counts = counts;
    this.symbols = symbols;
  }

  decode(reader: DeflateBitReader): number {
    let code = 0;
    let first = 0;
    let index = 0;
    for (let len = 1; len <= MAX_HUFFMAN_BITS; len++) {
      code |= reader.bits(1);
      const count = this.counts[len];
      if (code - count < first) {
        return this.symbols[index + (code - first)];
      }
      index += count;
      first += count;
      first <<= 1;
      code <<= 1;
    }
    throw new Error('DEFLATE invalid Huffman code');
  }
}

/**
 * 由码长表构建规范 Huffman 表。
 * allowSingleCodeIncomplete 为 true 时只容忍“仅一个长度为 1 的码”的不完整表（距离表在单码等情形下合法）。
 */
export function buildHuffmanTable(
  lengths: Int32Array,
  offset: number,
  count: number,
  allowSingleCodeIncomplete: boolean,
  label: string
): HuffmanTable {
  const counts = new Int32Array(MAX_HUFFMAN_BITS + 1);
  let nonZero = 0;
  for (let i = 0; i < count; i++) {
    const length = lengths[offset + i];
    if (length < 0 || length > MAX_HUFFMAN_BITS) {
      throw new Error('DEFLATE invalid code length in ' + label + ' table');
    }
    counts[length] += 1;
    if (length > 0) {
      nonZero += 1;
    }
  }
  const symbols = new Int32Array(nonZero);
  if (nonZero === 0) {
    return new HuffmanTable(counts, symbols);
  }
  let left = 1;
  for (let len = 1; len <= MAX_HUFFMAN_BITS; len++) {
    left <<= 1;
    left -= counts[len];
    if (left < 0) {
      throw new Error('DEFLATE over-subscribed ' + label + ' table');
    }
  }
  if (left > 0 && !(allowSingleCodeIncomplete && counts[0] + counts[1] === count)) {
    throw new Error('DEFLATE incomplete ' + label + ' table');
  }
  const offsets = new Int32Array(MAX_HUFFMAN_BITS + 1);
  let running = 0;
  for (let len = 1; len <= MAX_HUFFMAN_BITS; len++) {
    offsets[len] = running;
    running += counts[len];
  }
  for (let i = 0; i < count; i++) {
    const length = lengths[offset + i];
    if (length > 0) {
      symbols[offsets[length]] = i;
      offsets[length] += 1;
    }
  }
  return new HuffmanTable(counts, symbols);
}
