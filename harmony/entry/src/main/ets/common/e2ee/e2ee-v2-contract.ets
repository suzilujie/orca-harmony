import { concatBytes, uint32BE } from './e2ee-bytes';
import { decodeCanonicalBase64, encodeUtf8 } from './e2ee-codec';

/**
 * E2EE v2 握手契约（contract）：hello / ready 字段校验与握手记录（transcript）编码。
 * 与主机端 mobile-e2ee-v2-contract.ts 行为对齐：
 * - 握手对象与上下文按“精确字段集合”校验，不多不少；
 * - 公钥与 nonce 必须是 32 字节规范 Base64；
 * - transcript 字段顺序与长度前缀编码和主机端逐字节一致。
 */

export const MOBILE_E2EE_V2_PROTOCOL = 'orca-mobile-e2ee';
export const MOBILE_E2EE_V2_TRANSCRIPT_DOMAIN = 'orca-mobile-e2ee/v2/transcript';

export type MobileE2EETransport = 'direct' | 'relay';

export interface MobileE2EEV2Context {
  protocol: string;
  initiator: string;
  responder: string;
  transport: string;
  relayHostId?: string;
}

export interface MobileE2EEV2Capabilities {
  framing: number[];
  payloadKinds: string[];
  ciphers?: string[];
}

export interface MobileE2EEV2Hello {
  type: string;
  v: number;
  clientPublicKeyB64: string;
  clientNonceB64: string;
  capabilities: MobileE2EEV2Capabilities;
  context: MobileE2EEV2Context;
}

export interface MobileE2EEV2Selection {
  framing: number;
  payloadKinds: string[];
  cipher?: string;
}

export interface MobileE2EEV2Ready {
  type: string;
  v: number;
  desktopPublicKeyB64: string;
  clientNonceB64: string;
  desktopNonceB64: string;
  selection: MobileE2EEV2Selection;
  context: MobileE2EEV2Context;
}

export interface MobileE2EEV2Handshake {
  hello: MobileE2EEV2Hello;
  ready: MobileE2EEV2Ready;
  clientPublicKey: Uint8Array;
  desktopPublicKey: Uint8Array;
  clientNonce: Uint8Array;
  desktopNonce: Uint8Array;
}

type JsonMap = Record<string, Object | null>;

interface TranscriptField {
  name: string;
  value: Uint8Array;
}

/** 校验主机返回的 e2ee_ready；不合法返回 null。hello 也会被复核为合法形状。 */
export function validateMobileE2EEV2Handshake(
  hello: MobileE2EEV2Hello,
  ready: Object | null
): MobileE2EEV2Handshake | null {
  const helloMap = asJsonMap(hello as Object);
  const readyMap = asJsonMap(ready);
  if (helloMap === null || readyMap === null) {
    return null;
  }
  if (!isExactRecord(helloMap, ['type', 'v', 'clientPublicKeyB64', 'clientNonceB64', 'capabilities', 'context']) ||
    !isExactRecord(readyMap, ['type', 'v', 'desktopPublicKeyB64', 'clientNonceB64', 'desktopNonceB64', 'selection', 'context'])) {
    return null;
  }
  if (readString(helloMap, 'type') !== 'e2ee_hello' || readNumber(helloMap, 'v') !== 2 ||
    readString(readyMap, 'type') !== 'e2ee_ready' || readNumber(readyMap, 'v') !== 2) {
    return null;
  }

  const capabilitiesMap = asJsonMap(readMember(helloMap, 'capabilities'));
  const selectionMap = asJsonMap(readMember(readyMap, 'selection'));
  if (capabilitiesMap === null || selectionMap === null) {
    return null;
  }
  const capabilitiesValidation = validateCapabilities(capabilitiesMap);
  if (!capabilitiesValidation.valid) {
    return null;
  }
  const selection = validateSelection(selectionMap, capabilitiesValidation.ciphers);
  if (selection === null) {
    return null;
  }

  const helloClientNonceB64 = readString(helloMap, 'clientNonceB64');
  const readyClientNonceB64 = readString(readyMap, 'clientNonceB64');
  if (helloClientNonceB64 === null || readyClientNonceB64 === null ||
    readyClientNonceB64 !== helloClientNonceB64) {
    return null;
  }

  const helloContext = parseContext(asJsonMap(readMember(helloMap, 'context')));
  const readyContext = parseContext(asJsonMap(readMember(readyMap, 'context')));
  if (helloContext === null || readyContext === null || !contextsEqual(helloContext, readyContext)) {
    return null;
  }

  const clientPublicKeyB64 = readString(helloMap, 'clientPublicKeyB64');
  const desktopPublicKeyB64 = readString(readyMap, 'desktopPublicKeyB64');
  const desktopNonceB64 = readString(readyMap, 'desktopNonceB64');
  if (clientPublicKeyB64 === null || desktopPublicKeyB64 === null || desktopNonceB64 === null) {
    return null;
  }
  const clientPublicKey = decodeCanonicalBytes(clientPublicKeyB64, 32);
  const desktopPublicKey = decodeCanonicalBytes(desktopPublicKeyB64, 32);
  const clientNonce = decodeCanonicalBytes(helloClientNonceB64, 32);
  const desktopNonce = decodeCanonicalBytes(desktopNonceB64, 32);
  if (clientPublicKey === null || desktopPublicKey === null || clientNonce === null || desktopNonce === null) {
    return null;
  }

  const capabilities: MobileE2EEV2Capabilities = {
    framing: capabilitiesValidation.framing,
    payloadKinds: capabilitiesValidation.payloadKinds
  };
  if (capabilitiesValidation.ciphers !== undefined) {
    capabilities.ciphers = capabilitiesValidation.ciphers;
  }
  const normalizedHello: MobileE2EEV2Hello = {
    type: 'e2ee_hello',
    v: 2,
    clientPublicKeyB64: clientPublicKeyB64,
    clientNonceB64: helloClientNonceB64,
    capabilities: capabilities,
    context: helloContext
  };
  const normalizedReady: MobileE2EEV2Ready = {
    type: 'e2ee_ready',
    v: 2,
    desktopPublicKeyB64: desktopPublicKeyB64,
    clientNonceB64: readyClientNonceB64,
    desktopNonceB64: desktopNonceB64,
    selection: selection,
    context: readyContext
  };
  return {
    hello: normalizedHello,
    ready: normalizedReady,
    clientPublicKey: clientPublicKey,
    desktopPublicKey: desktopPublicKey,
    clientNonce: clientNonce,
    desktopNonce: desktopNonce
  };
}

/** 按主机端固定顺序编码握手记录：每字段 uint32(名字长度) || 名字 || uint32(值长度) || 值。 */
export function encodeMobileE2EEV2Transcript(handshake: MobileE2EEV2Handshake): Uint8Array {
  const hello = handshake.hello;
  const ready = handshake.ready;
  const fields: TranscriptField[] = [];
  fields.push(makeField('domain', encodeUtf8(MOBILE_E2EE_V2_TRANSCRIPT_DOMAIN)));
  fields.push(makeField('mobile-to-desktop.type', encodeUtf8(hello.type)));
  fields.push(makeField('mobile-to-desktop.version', uint32BE(hello.v)));
  fields.push(makeField('mobile-to-desktop.client-public-key', handshake.clientPublicKey));
  fields.push(makeField('mobile-to-desktop.client-nonce', handshake.clientNonce));
  fields.push(makeField('mobile-to-desktop.capabilities.framing', encodeNumberList(hello.capabilities.framing)));
  fields.push(makeField('mobile-to-desktop.capabilities.payload-kinds', encodeStringList(hello.capabilities.payloadKinds)));
  if (hello.capabilities.ciphers !== undefined) {
    fields.push(makeField('mobile-to-desktop.capabilities.ciphers', encodeStringList(hello.capabilities.ciphers)));
  }
  appendContextFields(fields, 'mobile-to-desktop', hello.context);
  fields.push(makeField('desktop-to-mobile.type', encodeUtf8(ready.type)));
  fields.push(makeField('desktop-to-mobile.version', uint32BE(ready.v)));
  fields.push(makeField('desktop-to-mobile.desktop-public-key', handshake.desktopPublicKey));
  fields.push(makeField('desktop-to-mobile.client-nonce-echo', handshake.clientNonce));
  fields.push(makeField('desktop-to-mobile.desktop-nonce', handshake.desktopNonce));
  fields.push(makeField('desktop-to-mobile.selection.framing', uint32BE(ready.selection.framing)));
  fields.push(makeField('desktop-to-mobile.selection.payload-kinds', encodeStringList(ready.selection.payloadKinds)));
  if (ready.selection.cipher !== undefined) {
    fields.push(makeField('desktop-to-mobile.selection.cipher', encodeUtf8(ready.selection.cipher)));
  }
  appendContextFields(fields, 'desktop-to-mobile', ready.context);
  return encodeFields(fields);
}

interface CapabilitiesValidation {
  valid: boolean;
  framing: number[];
  payloadKinds: string[];
  ciphers?: string[];
}

function validateCapabilities(map: JsonMap): CapabilitiesValidation {
  const ciphersMember = readMember(map, 'ciphers');
  const hasCiphers = ciphersMember !== undefined;
  if (!isExactRecord(map, hasCiphers ? ['framing', 'payloadKinds', 'ciphers'] : ['framing', 'payloadKinds'])) {
    return invalidCapabilities();
  }
  const framing = readNumberArray(map, 'framing');
  const payloadKinds = readStringArray(map, 'payloadKinds');
  if (framing === null || framing.length !== 1 || framing[0] !== 2 ||
    payloadKinds === null || !isTextBinaryPayloadKinds(payloadKinds)) {
    return invalidCapabilities();
  }
  const result: CapabilitiesValidation = {
    valid: true,
    framing: framing,
    payloadKinds: payloadKinds
  };
  if (!hasCiphers) {
    return result;
  }
  const ciphers = readStringArray(map, 'ciphers');
  if (ciphers === null || !isValidCipherList(ciphers)) {
    return invalidCapabilities();
  }
  result.ciphers = ciphers;
  return result;
}

function invalidCapabilities(): CapabilitiesValidation {
  const error: CapabilitiesValidation = { valid: false, framing: [], payloadKinds: [] };
  return error;
}

function validateSelection(map: JsonMap, helloCiphers: string[] | undefined): MobileE2EEV2Selection | null {
  const hasHelloCiphers = helloCiphers !== undefined;
  if (!isExactRecord(map, hasHelloCiphers ? ['framing', 'payloadKinds', 'cipher'] : ['framing', 'payloadKinds'])) {
    return null;
  }
  const framing = readNumber(map, 'framing');
  const payloadKinds = readStringArray(map, 'payloadKinds');
  if (framing !== 2 || payloadKinds === null || !isTextBinaryPayloadKinds(payloadKinds)) {
    return null;
  }
  const selection: MobileE2EEV2Selection = { framing: 2, payloadKinds: payloadKinds };
  if (!hasHelloCiphers || helloCiphers === undefined) {
    return selection;
  }
  const cipher = readString(map, 'cipher');
  if (cipher === null || !isValidCipher(cipher) || !containsString(helloCiphers, cipher)) {
    return null;
  }
  selection.cipher = cipher;
  return selection;
}

function parseContext(map: JsonMap | null): MobileE2EEV2Context | null {
  if (map === null) {
    return null;
  }
  const transport = readString(map, 'transport');
  const keys = transport === 'relay'
    ? ['protocol', 'initiator', 'responder', 'transport', 'relayHostId']
    : ['protocol', 'initiator', 'responder', 'transport'];
  if (!isExactRecord(map, keys)) {
    return null;
  }
  const protocol = readString(map, 'protocol');
  const initiator = readString(map, 'initiator');
  const responder = readString(map, 'responder');
  if (protocol !== MOBILE_E2EE_V2_PROTOCOL || initiator !== 'mobile' || responder !== 'desktop') {
    return null;
  }
  if (transport !== 'direct' && transport !== 'relay') {
    return null;
  }
  const context: MobileE2EEV2Context = {
    protocol: protocol,
    initiator: initiator,
    responder: responder,
    transport: transport
  };
  if (transport === 'relay') {
    const relayHostId = readString(map, 'relayHostId');
    if (relayHostId === null || !isBase64Url16(relayHostId)) {
      return null;
    }
    context.relayHostId = relayHostId;
  }
  return context;
}

function contextsEqual(left: MobileE2EEV2Context, right: MobileE2EEV2Context): boolean {
  return left.protocol === right.protocol &&
    left.initiator === right.initiator &&
    left.responder === right.responder &&
    left.transport === right.transport &&
    left.relayHostId === right.relayHostId;
}

function isValidCipher(value: string): boolean {
  return value === 'xsalsa20-poly1305' || value === 'aes-256-gcm';
}

function isValidCipherList(ciphers: string[]): boolean {
  if (ciphers.length < 1 || ciphers.length > 2) {
    return false;
  }
  for (let i = 0; i < ciphers.length; i++) {
    if (!isValidCipher(ciphers[i])) {
      return false;
    }
    for (let j = 0; j < i; j++) {
      if (ciphers[j] === ciphers[i]) {
        return false;
      }
    }
  }
  return true;
}

function containsString(values: string[], target: string): boolean {
  for (let i = 0; i < values.length; i++) {
    if (values[i] === target) {
      return true;
    }
  }
  return false;
}

function isTextBinaryPayloadKinds(values: string[]): boolean {
  return values.length === 2 && values[0] === 'text' && values[1] === 'binary';
}

/** 16 位 Base64URL 字符集，等价主机端 /^[A-Za-z0-9_-]{16}$/。 */
function isBase64Url16(value: string): boolean {
  if (value.length !== 16) {
    return false;
  }
  for (let i = 0; i < 16; i++) {
    const code = value.charCodeAt(i);
    const isDigit = code >= 48 && code <= 57;
    const isUpper = code >= 65 && code <= 90;
    const isLower = code >= 97 && code <= 122;
    const isMark = code === 45 || code === 95;
    if (!isDigit && !isUpper && !isLower && !isMark) {
      return false;
    }
  }
  return true;
}

function decodeCanonicalBytes(value: string, length: number): Uint8Array | null {
  const bytes = decodeCanonicalBase64(value, Math.ceil(length / 3) * 4);
  if (bytes === null || bytes.length !== length) {
    return null;
  }
  return bytes;
}

function makeField(name: string, value: Uint8Array): TranscriptField {
  const field: TranscriptField = { name: name, value: value };
  return field;
}

function appendContextFields(fields: TranscriptField[], prefix: string, context: MobileE2EEV2Context): void {
  fields.push(makeField(prefix + '.context.protocol', encodeUtf8(context.protocol)));
  fields.push(makeField(prefix + '.context.initiator', encodeUtf8(context.initiator)));
  fields.push(makeField(prefix + '.context.responder', encodeUtf8(context.responder)));
  fields.push(makeField(prefix + '.context.transport', encodeUtf8(context.transport)));
  fields.push(makeField(prefix + '.context.relay-host-id', encodeUtf8(context.relayHostId !== undefined ? context.relayHostId : '')));
}

function encodeFields(fields: TranscriptField[]): Uint8Array {
  const parts: Uint8Array[] = [];
  for (let i = 0; i < fields.length; i++) {
    const nameBytes = encodeUtf8(fields[i].name);
    parts.push(uint32BE(nameBytes.length));
    parts.push(nameBytes);
    parts.push(uint32BE(fields[i].value.length));
    parts.push(fields[i].value);
  }
  return concatBytes(parts);
}

function encodeNumberList(values: number[]): Uint8Array {
  const parts: Uint8Array[] = [uint32BE(values.length)];
  for (let i = 0; i < values.length; i++) {
    parts.push(uint32BE(values[i]));
  }
  return concatBytes(parts);
}

function encodeStringList(values: string[]): Uint8Array {
  const parts: Uint8Array[] = [uint32BE(values.length)];
  for (let i = 0; i < values.length; i++) {
    const bytes = encodeUtf8(values[i]);
    parts.push(uint32BE(bytes.length));
    parts.push(bytes);
  }
  return concatBytes(parts);
}

function asJsonMap(value: Object | null | undefined): JsonMap | null {
  if (value === null || value === undefined) {
    return null;
  }
  if (typeof value !== 'object' || Array.isArray(value)) {
    return null;
  }
  return value as JsonMap;
}

function readMember(map: JsonMap, key: string): Object | null | undefined {
  const value: Object | null | undefined = map[key];
  return value;
}

function isExactRecord(map: JsonMap, expectedKeys: string[]): boolean {
  const actual = Object.keys(map).sort();
  const expected = expectedKeys.slice().sort();
  if (actual.length !== expected.length) {
    return false;
  }
  for (let i = 0; i < expected.length; i++) {
    if (actual[i] !== expected[i]) {
      return false;
    }
  }
  return true;
}

function readString(map: JsonMap, key: string): string | null {
  const value = readMember(map, key);
  if (typeof value !== 'string') {
    return null;
  }
  return value as string;
}

function readNumber(map: JsonMap, key: string): number | null {
  const value = readMember(map, key);
  if (typeof value !== 'number') {
    return null;
  }
  return value as number;
}

function readStringArray(map: JsonMap, key: string): string[] | null {
  const value = readMember(map, key);
  if (value === null || value === undefined || !Array.isArray(value)) {
    return null;
  }
  const items = value as Object[];
  const out: string[] = [];
  for (let i = 0; i < items.length; i++) {
    if (typeof items[i] !== 'string') {
      return null;
    }
    out.push(items[i] as string);
  }
  return out;
}

function readNumberArray(map: JsonMap, key: string): number[] | null {
  const value = readMember(map, key);
  if (value === null || value === undefined || !Array.isArray(value)) {
    return null;
  }
  const items = value as Object[];
  const out: number[] = [];
  for (let i = 0; i < items.length; i++) {
    if (typeof items[i] !== 'number') {
      return null;
    }
    out.push(items[i] as number);
  }
  return out;
}
