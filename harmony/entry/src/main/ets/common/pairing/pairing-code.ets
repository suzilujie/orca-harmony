import { url } from '@kit.ArkTS';
import { decodeBase64, decodeUtf8, encodeBase64, encodeUtf8 } from '../e2ee/e2ee-codec';

/**
 * 配对码解析（pairing code parsing）：对应主机端 mobile-relay-pairing-offer.ts 与 shared pairing.ts。
 * 支持桌面端二维码里的 orca://pair?code=...、orca://pair#... 以及纯 Base64URL 配对码。
 * 与主机端差异：错误细分原因与主机端 parsePairingCodeDetailed 一致；主机端未知字段会被丢弃，
 * hostDescriptor 不合法时整体丢弃而不拒绝配对；relay 邀请过期按传入的 nowMs 判定（默认本机时间）。
 */

export const PAIRING_OFFER_VERSION = 2;
export const PAIRING_CODE_MAX_CHARACTERS = 128 * 1024;
export const PAIRING_INPUT_MAX_CHARACTERS = PAIRING_CODE_MAX_CHARACTERS + 1024;
export const PAIRING_ENDPOINT_MAX_CHARACTERS = 16 * 1024;
export const PAIRING_DEVICE_TOKEN_MAX_CHARACTERS = 64 * 1024;
export const PAIRING_PUBLIC_KEY_MAX_CHARACTERS = 4 * 1024;
export const PAIRING_RELAY_URL_MAX_CHARACTERS = 2048;

const PAIRED_DEVICE_ID_MAX_CHARACTERS = 128;
const MAX_INVITE_TTL_MS = 10 * 60 * 1000;
const INVITE_EXPIRY_CLOCK_SKEW_MS = 30 * 1000;
const MAX_SAFE_INTEGER = 9007199254740991;
const BASE64_URL_ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-';
const BASE64_STD_ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
const HEX_LOWER = '0123456789abcdef';

export type PairingCodeParseFailureReason =
  | 'empty'
  | 'extra-text-or-quotes'
  | 'whitespace-in-code'
  | 'incomplete-code'
  | 'mobile-only'
  | 'expired-link'
  | 'unsupported-version'
  | 'incompatible-payload'
  | 'invalid-input';

export interface PairingHostDescriptor {
  installationId: string;
  machineBinding?: string;
}

export interface PairingRelayOffer {
  v: 1;
  directorUrl: string;
  cellUrl: string;
  assignmentEpoch: number;
  relayHostId: string;
  inviteToken: string;
  e2eeFraming: 2;
  inviteExpiresAt: number;
}

export interface PairingOffer {
  v: 2;
  endpoint: string;
  deviceToken: string;
  publicKeyB64: string;
  pairedDeviceId?: string;
  scope?: 'mobile' | 'runtime';
  relay?: PairingRelayOffer;
  hostDescriptor?: PairingHostDescriptor;
}

export interface ParsePairingCodeDetailedResult {
  ok: boolean;
  offer?: PairingOffer;
  reason?: PairingCodeParseFailureReason;
}

interface OfferMap {
  value: Object | null | undefined;
  present: boolean;
}

type JsonMap = Record<string, Object | null>;

export function normalizePairingBase64(base64url: string): string {
  if (base64url.length === 0 || base64url.length > PAIRING_CODE_MAX_CHARACTERS) {
    throw new Error('Invalid pairing code');
  }
  let padding = 0;
  let seenPadding = false;
  let bodyLength = 0;
  for (let i = 0; i < base64url.length; i++) {
    const code = base64url.charCodeAt(i);
    if (code === 61) {
      seenPadding = true;
      padding += 1;
      if (padding > 2) {
        throw new Error('Invalid pairing code');
      }
      continue;
    }
    if (seenPadding) {
      throw new Error('Invalid pairing code');
    }
    if (!isCharIn(code, BASE64_URL_ALPHABET) && code !== 43 && code !== 47) {
      throw new Error('Invalid pairing code');
    }
    bodyLength += 1;
  }
  if (bodyLength === 0) {
    throw new Error('Invalid pairing code');
  }
  let converted = '';
  for (let i = 0; i < base64url.length; i++) {
    const ch = base64url.charAt(i);
    if (ch === '=') {
      break;
    }
    converted += ch === '-' ? '+' : (ch === '_' ? '/' : ch);
  }
  if (converted.length % 4 === 1) {
    throw new Error('Invalid pairing code');
  }
  const targetLength = Math.ceil(converted.length / 4) * 4;
  while (converted.length < targetLength) {
    converted += '=';
  }
  return converted;
}

export function extractPairingCodeFromUrl(value: string): string | null {
  let parsed: url.URL;
  try {
    parsed = url.URL.parseURL(value);
  } catch (error) {
    return null;
  }
  if (parsed.protocol !== 'orca:' || parsed.hostname !== 'pair') {
    return null;
  }
  if (parsed.pathname !== '' && parsed.pathname !== '/') {
    return null;
  }
  const code = parsed.searchParams.get('code');
  if (typeof code === 'string' && code.length > 0) {
    return code;
  }
  if (typeof parsed.hash === 'string' && parsed.hash.length > 1) {
    return parsed.hash.substring(1);
  }
  return null;
}

export function parsePairingCode(input: string, nowMs: number = Date.now()): PairingOffer | null {
  const result = parsePairingCodeDetailed(input, nowMs);
  return result.ok && result.offer !== undefined ? result.offer : null;
}

export function parsePairingCodeDetailed(
  input: string,
  nowMs: number = Date.now()
): ParsePairingCodeDetailedResult {
  if (input.length > PAIRING_INPUT_MAX_CHARACTERS) {
    return failure('invalid-input');
  }
  const trimmed = input.trim();
  if (trimmed.length === 0) {
    return failure('empty');
  }
  if (hasSurroundingQuotesOrExtraText(trimmed)) {
    return failure('extra-text-or-quotes');
  }

  const isOrcaUrl = trimmed.toLowerCase().startsWith('orca://');
  let code = '';
  if (isOrcaUrl) {
    const extracted = extractPairingCodeFromUrl(trimmed);
    if (extracted === null) {
      return failure('invalid-input');
    }
    code = extracted;
  } else {
    if (startsWithUriScheme(trimmed)) {
      return failure('invalid-input');
    }
    code = trimmed;
  }

  if (hasWhitespace(code)) {
    const reason: PairingCodeParseFailureReason =
      isOrcaUrl || startsWithEyJBase64(code, true) ? 'whitespace-in-code' : 'invalid-input';
    return failure(reason);
  }

  let base64 = '';
  try {
    base64 = normalizePairingBase64(code);
  } catch (error) {
    const reason: PairingCodeParseFailureReason =
      isOrcaUrl || isEyJBase64Token(code) ? 'incomplete-code' : 'invalid-input';
    return failure(reason);
  }

  let json = '';
  let raw: Object | null = null;
  try {
    json = decodeUtf8(decodeBase64(base64));
    raw = JSON.parse(json) as Object | null;
  } catch (error) {
    const reason: PairingCodeParseFailureReason =
      isOrcaUrl || trimStart(json).startsWith('{') ? 'incomplete-code' : 'invalid-input';
    return failure(reason);
  }

  const offer = validatePairingOffer(raw, nowMs);
  if (offer !== null) {
    const success: ParsePairingCodeDetailedResult = { ok: true, offer: offer };
    return success;
  }
  return failure(classifyInvalidPairingPayload(raw, nowMs));
}

function validatePairingOffer(raw: Object | null, nowMs: number): PairingOffer | null {
  const map = asJsonMap(raw);
  if (map === null) {
    return null;
  }
  if (readNumber(map, 'v') !== PAIRING_OFFER_VERSION) {
    return null;
  }
  const endpoint = readString(map, 'endpoint');
  const deviceToken = readString(map, 'deviceToken');
  const publicKeyB64 = readString(map, 'publicKeyB64');
  if (endpoint === null || endpoint.length === 0 || endpoint.length > PAIRING_ENDPOINT_MAX_CHARACTERS) {
    return null;
  }
  if (deviceToken === null || deviceToken.length === 0 ||
    deviceToken.length > PAIRING_DEVICE_TOKEN_MAX_CHARACTERS) {
    return null;
  }
  if (publicKeyB64 === null || publicKeyB64.length === 0 ||
    publicKeyB64.length > PAIRING_PUBLIC_KEY_MAX_CHARACTERS) {
    return null;
  }

  const offer: PairingOffer = {
    v: 2,
    endpoint: endpoint,
    deviceToken: deviceToken,
    publicKeyB64: publicKeyB64
  };

  const pairedDeviceIdMember = readMember(map, 'pairedDeviceId');
  if (pairedDeviceIdMember.present) {
    if (typeof pairedDeviceIdMember.value !== 'string') {
      return null;
    }
    const pairedDeviceId = pairedDeviceIdMember.value as string;
    if (pairedDeviceId.length === 0 || pairedDeviceId.length > PAIRED_DEVICE_ID_MAX_CHARACTERS) {
      return null;
    }
    offer.pairedDeviceId = pairedDeviceId;
  }

  const scopeMember = readMember(map, 'scope');
  if (scopeMember.present) {
    if (scopeMember.value !== 'mobile' && scopeMember.value !== 'runtime') {
      return null;
    }
    offer.scope = scopeMember.value as 'mobile' | 'runtime';
  }

  const relayMember = readMember(map, 'relay');
  if (relayMember.present) {
    const relay = validateRelayOffer(relayMember.value, nowMs);
    if (relay === null) {
      return null;
    }
    offer.relay = relay;
  }

  const descriptorMember = readMember(map, 'hostDescriptor');
  if (descriptorMember.present) {
    const descriptor = validateHostDescriptor(descriptorMember.value);
    if (descriptor !== null) {
      offer.hostDescriptor = descriptor;
    }
  }

  if (offer.relay !== undefined && offer.scope === 'runtime') {
    return null;
  }
  if (offer.relay !== undefined && !isCanonicalBase64Key(offer.publicKeyB64)) {
    return null;
  }
  return offer;
}

function validateRelayOffer(value: Object | null | undefined, nowMs: number): PairingRelayOffer | null {
  const map = asJsonMap(value);
  if (map === null) {
    return null;
  }
  if (readNumber(map, 'v') !== 1 || readNumber(map, 'e2eeFraming') !== 2) {
    return null;
  }
  const directorUrl = readString(map, 'directorUrl');
  const cellUrl = readString(map, 'cellUrl');
  if (directorUrl === null || directorUrl.length === 0 || directorUrl.length > PAIRING_RELAY_URL_MAX_CHARACTERS ||
    !isCanonicalHttpsOrigin(directorUrl)) {
    return null;
  }
  if (cellUrl === null || cellUrl.length === 0 || cellUrl.length > PAIRING_RELAY_URL_MAX_CHARACTERS ||
    !isCanonicalHttpsOrigin(cellUrl)) {
    return null;
  }
  const assignmentEpoch = readNumber(map, 'assignmentEpoch');
  if (assignmentEpoch === null || !Number.isInteger(assignmentEpoch) ||
    assignmentEpoch < 0 || assignmentEpoch > MAX_SAFE_INTEGER) {
    return null;
  }
  const relayHostId = readString(map, 'relayHostId');
  if (relayHostId === null || !isBase64UrlExact(relayHostId, 16)) {
    return null;
  }
  const inviteToken = readString(map, 'inviteToken');
  if (inviteToken === null || !isBase64UrlExact(inviteToken, 43)) {
    return null;
  }
  const inviteExpiresAt = readNumber(map, 'inviteExpiresAt');
  if (inviteExpiresAt === null || !Number.isInteger(inviteExpiresAt)) {
    return null;
  }
  if (inviteExpiresAt <= nowMs || inviteExpiresAt > nowMs + MAX_INVITE_TTL_MS + INVITE_EXPIRY_CLOCK_SKEW_MS) {
    return null;
  }
  return {
    v: 1,
    directorUrl: directorUrl,
    cellUrl: cellUrl,
    assignmentEpoch: assignmentEpoch,
    relayHostId: relayHostId,
    inviteToken: inviteToken,
    e2eeFraming: 2,
    inviteExpiresAt: inviteExpiresAt
  };
}

function validateHostDescriptor(value: Object | null | undefined): PairingHostDescriptor | null {
  const map = asJsonMap(value);
  if (map === null) {
    return null;
  }
  const installationId = readString(map, 'installationId');
  if (installationId === null || !isUuidV4(installationId)) {
    return null;
  }
  const descriptor: PairingHostDescriptor = { installationId: installationId };
  const machineBindingMember = readMember(map, 'machineBinding');
  if (machineBindingMember.present) {
    if (typeof machineBindingMember.value !== 'string') {
      return null;
    }
    const machineBinding = machineBindingMember.value as string;
    if (!isBase64UrlExact(machineBinding, 43)) {
      return null;
    }
    descriptor.machineBinding = machineBinding;
  }
  return descriptor;
}

function classifyInvalidPairingPayload(raw: Object | null, nowMs: number): PairingCodeParseFailureReason {
  const map = asJsonMap(raw);
  if (map === null) {
    return 'invalid-input';
  }
  if (readString(map, 'scope') === 'mobile') {
    return 'mobile-only';
  }
  const version = readNumber(map, 'v');
  if (version !== null && version !== PAIRING_OFFER_VERSION) {
    return 'unsupported-version';
  }
  const relayMap = asJsonMap(readMember(map, 'relay').value);
  if (relayMap !== null) {
    const inviteExpiresAt = readNumber(relayMap, 'inviteExpiresAt');
    if (inviteExpiresAt !== null && inviteExpiresAt <= nowMs) {
      return 'expired-link';
    }
  }
  return 'incompatible-payload';
}

function failure(reason: PairingCodeParseFailureReason): ParsePairingCodeDetailedResult {
  const result: ParsePairingCodeDetailedResult = { ok: false, reason: reason };
  return result;
}

function hasSurroundingQuotesOrExtraText(trimmed: string): boolean {
  const lower = trimmed.toLowerCase();
  const pairIndex = lower.indexOf('orca://pair');
  if (pairIndex > 0) {
    return true;
  }
  if (pairIndex === 0 && isTrailingWrapper(trimmed.charAt(trimmed.length - 1))) {
    return true;
  }
  const unwrapped = stripOuterWrappers(trimmed).trim();
  if (unwrapped !== trimmed &&
    (unwrapped.toLowerCase().startsWith('orca://') || startsWithEyJBase64(unwrapped, true))) {
    return true;
  }
  return false;
}

function stripOuterWrappers(value: string): string {
  let start = 0;
  while (start < value.length && isLeadingWrapper(value.charAt(start))) {
    start += 1;
  }
  let end = value.length;
  while (end > start && isTrailingWrapper(value.charAt(end - 1))) {
    end -= 1;
  }
  return value.substring(start, end);
}

function isLeadingWrapper(ch: string): boolean {
  return ch === '\'' || ch === '"' || ch === '`' || ch === '<';
}

function isTrailingWrapper(ch: string): boolean {
  return ch === '\'' || ch === '"' || ch === '`' || ch === '>';
}

function startsWithUriScheme(value: string): boolean {
  const index = value.indexOf('://');
  if (index <= 0) {
    return false;
  }
  const first = value.charCodeAt(0);
  if (!((first >= 65 && first <= 90) || (first >= 97 && first <= 122))) {
    return false;
  }
  for (let i = 1; i < index; i++) {
    const code = value.charCodeAt(i);
    const isLetter = (code >= 65 && code <= 90) || (code >= 97 && code <= 122);
    const isDigit = code >= 48 && code <= 57;
    if (!isLetter && !isDigit && code !== 43 && code !== 45 && code !== 46) {
      return false;
    }
  }
  return true;
}

function hasWhitespace(value: string): boolean {
  for (let i = 0; i < value.length; i++) {
    const code = value.charCodeAt(i);
    if (code === 32 || code === 9 || code === 10 || code === 11 || code === 12 || code === 13) {
      return true;
    }
  }
  return false;
}

function startsWithEyJBase64(value: string, requireFollowing: boolean): boolean {
  if (!value.startsWith('eyJ')) {
    return false;
  }
  const minimumLength = requireFollowing ? 11 : 3;
  if (value.length < minimumLength) {
    return false;
  }
  for (let i = 3; i < minimumLength; i++) {
    const code = value.charCodeAt(i);
    if (!isCharIn(code, BASE64_STD_ALPHABET) && !isCharIn(code, BASE64_URL_ALPHABET)) {
      return false;
    }
  }
  return true;
}

function isEyJBase64Token(value: string): boolean {
  if (!value.startsWith('eyJ')) {
    return false;
  }
  let bodyLength = 0;
  let padding = 0;
  let seenPadding = false;
  for (let i = 3; i < value.length; i++) {
    const code = value.charCodeAt(i);
    if (code === 61) {
      seenPadding = true;
      padding += 1;
      if (padding > 2) {
        return false;
      }
      continue;
    }
    if (seenPadding) {
      return false;
    }
    if (!isCharIn(code, BASE64_STD_ALPHABET) && !isCharIn(code, BASE64_URL_ALPHABET)) {
      return false;
    }
    bodyLength += 1;
  }
  return bodyLength >= 1;
}

function isCanonicalHttpsOrigin(value: string): boolean {
  if (value.length > PAIRING_RELAY_URL_MAX_CHARACTERS ||
    encodeUtf8(value).length > PAIRING_RELAY_URL_MAX_CHARACTERS) {
    return false;
  }
  try {
    const parsed = url.URL.parseURL(value);
    return parsed.protocol === 'https:' && value === parsed.origin;
  } catch (error) {
    return false;
  }
}

function isCanonicalBase64Key(value: string): boolean {
  if (value.length !== 44 || value.charAt(43) !== '=') {
    return false;
  }
  for (let i = 0; i < 43; i++) {
    if (!isCharIn(value.charCodeAt(i), BASE64_STD_ALPHABET)) {
      return false;
    }
  }
  try {
    const decoded = decodeBase64(value);
    return decoded.length === 32 && encodeBase64(decoded) === value;
  } catch (error) {
    return false;
  }
}

function isBase64UrlExact(value: string, length: number): boolean {
  if (value.length !== length) {
    return false;
  }
  for (let i = 0; i < value.length; i++) {
    if (!isCharIn(value.charCodeAt(i), BASE64_URL_ALPHABET)) {
      return false;
    }
  }
  return true;
}

function isUuidV4(value: string): boolean {
  if (value.length !== 36) {
    return false;
  }
  if (value.charAt(8) !== '-' || value.charAt(13) !== '-' ||
    value.charAt(18) !== '-' || value.charAt(23) !== '-') {
    return false;
  }
  for (let i = 0; i < 36; i++) {
    if (i === 8 || i === 13 || i === 18 || i === 23) {
      continue;
    }
    if (HEX_LOWER.indexOf(value.charAt(i)) < 0) {
      return false;
    }
  }
  if (value.charAt(14) !== '4') {
    return false;
  }
  const variant = value.charAt(19);
  return variant === '8' || variant === '9' || variant === 'a' || variant === 'b';
}

function isCharIn(code: number, alphabet: string): boolean {
  return code < 128 && alphabet.indexOf(String.fromCharCode(code)) >= 0;
}

function trimStart(value: string): string {
  let index = 0;
  while (index < value.length && hasWhitespace(value.charAt(index))) {
    index += 1;
  }
  return value.substring(index);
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

function readMember(map: JsonMap, key: string): OfferMap {
  const value: Object | null | undefined = map[key];
  return { value: value, present: value !== undefined };
}

function readString(map: JsonMap, key: string): string | null {
  const member = readMember(map, key);
  if (!member.present || typeof member.value !== 'string') {
    return null;
  }
  return member.value as string;
}

function readNumber(map: JsonMap, key: string): number | null {
  const member = readMember(map, key);
  if (!member.present || typeof member.value !== 'number') {
    return null;
  }
  return member.value as number;
}
