/**
 * 有上限的同步 gzip 解压（RFC 1952 封装 + RFC 1951 DEFLATE 解码）。
 * 与主机端 fflate gunzipSync 的契约一致：只接受单个完整 gzip 成员，校验 CRC32 与 ISIZE；
 * 截断、坏码表、校验失败、尾部多余字节与输出超限都抛错。不依赖 @ohos.zlib 的异步 inflate，保住帧到达即处理的同步顺序。
 */

import {
  BoundedOutput,
  buildHuffmanTable,
  CODE_LENGTH_ORDER,
  DeflateBitReader,
  DIST_BASE,
  DIST_EXTRA,
  HuffmanTable,
  LENGTH_BASE,
  LENGTH_EXTRA
} from './e2ee-inflate';

interface DynamicTables {
  literal: HuffmanTable;
  distance: HuffmanTable;
}

let fixedLiteralTable: HuffmanTable | null = null;
let fixedDistanceTable: HuffmanTable | null = null;
let crcTable: Int32Array | null = null;

/** 解压单个 gzip 成员，输出最多 outputLimit 字节；超过上限立即抛错。 */
export function gunzipBounded(gzipped: Uint8Array, outputLimit: number): Uint8Array {
  if (outputLimit < 0) {
    throw new Error('Gzip output limit must not be negative');
  }
  const dataStart = skipGzipHeader(gzipped);
  const reader = new DeflateBitReader(gzipped, dataStart);
  const output = new BoundedOutput(outputLimit);
  inflateDeflate(reader, output);
  const trailerPos = reader.position();
  const bytes = output.finish();
  verifyGzipTrailer(gzipped, trailerPos, bytes);
  return bytes;
}

function fixedLiteral(): HuffmanTable {
  if (fixedLiteralTable === null) {
    const lengths = new Int32Array(288);
    let i = 0;
    for (; i < 144; i++) {
      lengths[i] = 8;
    }
    for (; i < 256; i++) {
      lengths[i] = 9;
    }
    for (; i < 280; i++) {
      lengths[i] = 7;
    }
    for (; i < 288; i++) {
      lengths[i] = 8;
    }
    fixedLiteralTable = buildHuffmanTable(lengths, 0, 288, false, 'fixed literal/length');
  }
  return fixedLiteralTable;
}

function fixedDistance(): HuffmanTable {
  if (fixedDistanceTable === null) {
    // 固定距离码为 5 位 32 个；符号 30、31 不在合法表内，解码时按非法距离码拒绝。
    const lengths = new Int32Array(32);
    lengths.fill(5);
    fixedDistanceTable = buildHuffmanTable(lengths, 0, 32, false, 'fixed distance');
  }
  return fixedDistanceTable;
}

function inflateDeflate(reader: DeflateBitReader, output: BoundedOutput): void {
  let last = 0;
  while (last === 0) {
    last = reader.bits(1);
    const type = reader.bits(2);
    if (type === 0) {
      readStoredBlock(reader, output);
    } else if (type === 1) {
      decodeHuffmanBlock(reader, fixedLiteral(), fixedDistance(), output);
    } else if (type === 2) {
      const tables = readDynamicTables(reader);
      decodeHuffmanBlock(reader, tables.literal, tables.distance, output);
    } else {
      throw new Error('DEFLATE invalid block type');
    }
  }
  reader.alignToByte();
}

function readStoredBlock(reader: DeflateBitReader, output: BoundedOutput): void {
  reader.alignToByte();
  const header = reader.peekBytes(0, 4);
  const length = header[0] | (header[1] << 8);
  const complement = header[2] | (header[3] << 8);
  if ((length ^ 0xffff) !== complement) {
    throw new Error('DEFLATE stored block length mismatch');
  }
  const payload = reader.peekBytes(4, length);
  output.appendSource(payload, 0, length);
  reader.skip(4 + length);
}

function decodeHuffmanBlock(
  reader: DeflateBitReader,
  literal: HuffmanTable,
  distance: HuffmanTable,
  output: BoundedOutput
): void {
  let symbol = literal.decode(reader);
  while (symbol !== 256) {
    if (symbol < 256) {
      output.push(symbol);
    } else if (symbol <= 285) {
      copyMatch(reader, symbol, distance, output);
    } else {
      throw new Error('DEFLATE invalid literal/length code');
    }
    symbol = literal.decode(reader);
  }
}

function copyMatch(
  reader: DeflateBitReader,
  symbol: number,
  distance: HuffmanTable,
  output: BoundedOutput
): void {
  const lengthIndex = symbol - 257;
  const length = LENGTH_BASE[lengthIndex] + reader.bits(LENGTH_EXTRA[lengthIndex]);
  const distanceSymbol = distance.decode(reader);
  if (distanceSymbol > 29) {
    throw new Error('DEFLATE invalid distance code');
  }
  const dist = DIST_BASE[distanceSymbol] + reader.bits(DIST_EXTRA[distanceSymbol]);
  output.copyBack(dist, length);
}

function readDynamicTables(reader: DeflateBitReader): DynamicTables {
  const nlen = 257 + reader.bits(5);
  const ndist = 1 + reader.bits(5);
  const ncode = 4 + reader.bits(4);
  if (nlen > 286 || ndist > 30) {
    throw new Error('DEFLATE dynamic block declares too many codes');
  }
  const codeLengthLengths = new Int32Array(19);
  for (let i = 0; i < ncode; i++) {
    codeLengthLengths[CODE_LENGTH_ORDER[i]] = reader.bits(3);
  }
  const codeLengthTable = buildHuffmanTable(codeLengthLengths, 0, 19, false, 'code length');
  const lengths = new Int32Array(nlen + ndist);
  let index = 0;
  while (index < nlen + ndist) {
    const symbol = codeLengthTable.decode(reader);
    if (symbol < 16) {
      lengths[index] = symbol;
      index += 1;
      continue;
    }
    index = applyLengthRepeat(reader, symbol, lengths, index, nlen + ndist);
  }
  if (lengths[256] === 0) {
    throw new Error('DEFLATE missing end-of-block code');
  }
  const tables: DynamicTables = {
    literal: buildHuffmanTable(lengths, 0, nlen, true, 'literal/length'),
    distance: buildHuffmanTable(lengths, nlen, ndist, true, 'distance')
  };
  return tables;
}

/** 处理码长表中的 16（重复前值）、17（短零串）、18（长零串），返回新的索引。 */
function applyLengthRepeat(
  reader: DeflateBitReader,
  symbol: number,
  lengths: Int32Array,
  index: number,
  total: number
): number {
  let repeat = 0;
  let value = 0;
  if (symbol === 16) {
    if (index === 0) {
      throw new Error('DEFLATE repeat with no previous code length');
    }
    value = lengths[index - 1];
    repeat = 3 + reader.bits(2);
  } else if (symbol === 17) {
    repeat = 3 + reader.bits(3);
  } else if (symbol === 18) {
    repeat = 11 + reader.bits(7);
  } else {
    throw new Error('DEFLATE invalid code length symbol');
  }
  if (index + repeat > total) {
    throw new Error('DEFLATE code lengths overflow');
  }
  for (let i = 0; i < repeat; i++) {
    lengths[index] = value;
    index += 1;
  }
  return index;
}

/** 校验 gzip 头并返回 DEFLATE 数据起点。 */
function skipGzipHeader(gzipped: Uint8Array): number {
  if (gzipped.length < 18) {
    throw new Error('Gzip stream too short');
  }
  if (gzipped[0] !== 0x1f || gzipped[1] !== 0x8b) {
    throw new Error('Gzip bad magic');
  }
  if (gzipped[2] !== 8) {
    throw new Error('Gzip unsupported compression method');
  }
  const flags = gzipped[3];
  if ((flags & 0xe0) !== 0) {
    throw new Error('Gzip reserved header flags set');
  }
  let pos = 10;
  if ((flags & 0x04) !== 0) {
    if (pos + 2 > gzipped.length) {
      throw new Error('Gzip stream truncated');
    }
    const extraLength = gzipped[pos] | (gzipped[pos + 1] << 8);
    pos += 2 + extraLength;
    if (pos > gzipped.length) {
      throw new Error('Gzip stream truncated');
    }
  }
  if ((flags & 0x08) !== 0) {
    pos = skipZeroTerminated(gzipped, pos);
  }
  if ((flags & 0x10) !== 0) {
    pos = skipZeroTerminated(gzipped, pos);
  }
  if ((flags & 0x02) !== 0) {
    pos += 2;
    if (pos > gzipped.length) {
      throw new Error('Gzip stream truncated');
    }
  }
  return pos;
}

function skipZeroTerminated(bytes: Uint8Array, start: number): number {
  let pos = start;
  while (pos < bytes.length && bytes[pos] !== 0) {
    pos += 1;
  }
  if (pos >= bytes.length) {
    throw new Error('Gzip stream truncated');
  }
  return pos + 1;
}

/** 校验 8 字节尾：CRC32、ISIZE，且成员之后不得再有多余字节。 */
function verifyGzipTrailer(gzipped: Uint8Array, trailerPos: number, bytes: Uint8Array): void {
  if (trailerPos + 8 > gzipped.length) {
    throw new Error('Gzip stream truncated');
  }
  if (crc32(bytes) !== readUint32LE(gzipped, trailerPos)) {
    throw new Error('Gzip CRC32 mismatch');
  }
  if ((bytes.length >>> 0) !== readUint32LE(gzipped, trailerPos + 4)) {
    throw new Error('Gzip size mismatch');
  }
  if (trailerPos + 8 !== gzipped.length) {
    throw new Error('Gzip trailing bytes after member');
  }
}

export function crc32(bytes: Uint8Array): number {
  const table = crc32Table();
  let crc = -1;
  for (let i = 0; i < bytes.length; i++) {
    crc = table[(crc ^ bytes[i]) & 0xff] ^ (crc >>> 8);
  }
  return (crc ^ -1) >>> 0;
}

function crc32Table(): Int32Array {
  if (crcTable === null) {
    const table = new Int32Array(256);
    for (let n = 0; n < 256; n++) {
      let c = n;
      for (let k = 0; k < 8; k++) {
        c = (c & 1) !== 0 ? (0xedb88320 ^ (c >>> 1)) : (c >>> 1);
      }
      table[n] = c;
    }
    crcTable = table;
  }
  return crcTable;
}

function readUint32LE(bytes: Uint8Array, offset: number): number {
  return (bytes[offset] | (bytes[offset + 1] << 8) | (bytes[offset + 2] << 16) | (bytes[offset + 3] << 24)) >>> 0;
}
