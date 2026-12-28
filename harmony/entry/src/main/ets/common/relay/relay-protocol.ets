/**
 * 中继协议（relay protocol）：对应共享 mobile-relay-phone-protocol.ts、relay-connect-url.ts、
 * mobile-relay-close-codes.ts、relay-host-close-reason.ts 与 relay-origin-kind.ts。
 * 负责升级地址拼接、严格解析 relay-hello / relay-moved（多余字段一律拒绝）、关闭码与来源分类。
 */

import { url } from '@kit.ArkTS';

export const RELAY_PHONE_AUTH_HEADER: string = 'authorization';
export const RELAY_PHONE_E2EE_HELLO_HEADER: string = 'x-orca-e2ee-hello';

export const RELAY_CLOSE_BAD_OUTER_CREDENTIAL: number = 4401;
export const RELAY_CLOSE_HOST_OFFLINE: number = 4404;
export const RELAY_CLOSE_PEER_DROPPED: number = 4408;
export const RELAY_CLOSE_WRONG_CELL: number = 4409;
export const RELAY_CLOSE_LIMIT_EXCEEDED: number = 4429;
export const RELAY_CLOSE_DRAINING: number = 4503;

export const RELAY_PHONE_CLOSE_REASON_HOST_ATTACH_TIMEOUT: string = 'attach-timeout';
export const RELAY_HOST_CLOSE_REASON_SIGNED_OUT: string = 'signed-out';

const MAX_SAFE_INTEGER = 9007199254740991;
const BASE64_URL_ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-';

export type RelayOriginKind = 'edge' | 'cell' | 'director' | 'other';

export interface RelayEndpoint {
  cellUrl: string;
  relayHostId: string;
  directorUrl?: string;
}

export interface RelayPhoneHello {
  ok: boolean;
  code?: number;
  credentialKind?: 'invite' | 'resume';
  leaseExpiresAt?: number;
  acceptedCredentialVersion?: number;
  acceptedAs?: 'current' | 'grace';
  resumeExpiresAt?: number;
  graceExpiresAt?: number;
  e2eeHelloForwarded?: boolean;
}

export interface RelayMoved {
  cellUrl: string;
  assignmentEpoch: number;
}

type JsonMap = Record<string, Object | null>;

export function encodeRelayPhoneAuthHeader(credential: string): string {
  return 'Bearer ' + credential;
}

/** 升级地址：与共享 relayConnectWebSocketUrl 一致，https 源转 wss 并拼 /v1/connect/<relayHostId>。 */
export function relayConnectWebSocketUrl(baseUrl: string, relayHostId: string): string {
  let parsed: url.URL;
  try {
    parsed = url.URL.parseURL(baseUrl);
  } catch (error) {
    throw new Error('Invalid relay URL');
  }
  let scheme = '';
  if (parsed.protocol === 'https:' || parsed.protocol === 'wss:') {
    scheme = 'wss://';
  } else if (parsed.protocol === 'http:' || parsed.protocol === 'ws:') {
    scheme = 'ws://';
  } else {
    throw new Error('Invalid relay URL protocol');
  }
  return scheme + parsed.host + '/v1/connect/' + encodeURIComponent(relayHostId);
}

/** 标准 Base64 转无填充 Base64URL（x-orca-e2ee-hello 头与凭据哈希用）。 */
export function toBase64Url(base64: string): string {
  let out = '';
  for (let i = 0; i < base64.length; i++) {
    const ch = base64.charAt(i);
    if (ch === '=') {
      continue;
    }
    out += ch === '+' ? '-' : (ch === '/' ? '_' : ch);
  }
  return out;
}

/** 严格解析 relay-hello 文本帧：字段集合与共享 RelayPhoneHelloSchema（zod strict）一致。 */
export function parseRelayPhoneHelloText(text: string): RelayPhoneHello | null {
  let parsed: Object | null = null;
  try {
    parsed = JSON.parse(text) as Object | null;
  } catch (error) {
    return null;
  }
  return parseRelayPhoneHelloValue(parsed);
}

export function parseRelayPhoneHelloValue(value: Object | null | undefined): RelayPhoneHello | null {
  const map = asJsonMap(value);
  if (map === null || readString(map, 'type') !== 'relay-hello') {
    return null;
  }
  const ok = readBoolean(map, 'ok');
  if (ok === null) {
    return null;
  }
  if (!ok) {
    if (!hasExactKeys(map, ['type', 'ok', 'code'], [])) {
      return null;
    }
    const code = readNumber(map, 'code');
    if (code === null || !Number.isInteger(code) || code < 4000 || code > 4999) {
      return null;
    }
    const rejected: RelayPhoneHello = { ok: false, code: code };
    return rejected;
  }
  const kind = readString(map, 'credentialKind');
  const leaseExpiresAt = readEpochMs(map, 'leaseExpiresAt');
  if (leaseExpiresAt === null) {
    return null;
  }
  if (kind === 'invite') {
    if (!hasExactKeys(map, ['type', 'ok', 'credentialKind', 'leaseExpiresAt'], ['e2eeHelloForwarded'])) {
      return null;
    }
    const hello: RelayPhoneHello = {
      ok: true,
      credentialKind: 'invite',
      leaseExpiresAt: leaseExpiresAt
    };
    return applyForwardedFlag(map, hello);
  }
  if (kind === 'resume') {
    const required = [
      'type', 'ok', 'credentialKind', 'leaseExpiresAt',
      'acceptedCredentialVersion', 'acceptedAs', 'resumeExpiresAt'
    ];
    if (!hasExactKeys(map, required, ['graceExpiresAt', 'e2eeHelloForwarded'])) {
      return null;
    }
    const version = readNumber(map, 'acceptedCredentialVersion');
    const acceptedAs = readString(map, 'acceptedAs');
    const resumeExpiresAt = readEpochMs(map, 'resumeExpiresAt');
    if (version === null || !Number.isInteger(version) || version <= 0) {
      return null;
    }
    if (acceptedAs !== 'current' && acceptedAs !== 'grace') {
      return null;
    }
    if (resumeExpiresAt === null) {
      return null;
    }
    const hello: RelayPhoneHello = {
      ok: true,
      credentialKind: 'resume',
      leaseExpiresAt: leaseExpiresAt,
      acceptedCredentialVersion: version,
      acceptedAs: acceptedAs,
      resumeExpiresAt: resumeExpiresAt
    };
    if (map['graceExpiresAt'] !== undefined) {
      const graceExpiresAt = readEpochMs(map, 'graceExpiresAt');
      if (graceExpiresAt === null) {
        return null;
      }
      hello.graceExpiresAt = graceExpiresAt;
    }
    return applyForwardedFlag(map, hello);
  }
  return null;
}

/** 严格解析 relay-moved（导流到所属 cell）：仅 type、v、cellUrl、assignmentEpoch 四个字段。 */
export function parseRelayMovedText(text: string): RelayMoved | null {
  let parsed: Object | null = null;
  try {
    parsed = JSON.parse(text) as Object | null;
  } catch (error) {
    return null;
  }
  return parseRelayMovedValue(parsed);
}

export function parseRelayMovedValue(value: Object | null | undefined): RelayMoved | null {
  const map = asJsonMap(value);
  if (map === null || !hasExactKeys(map, ['type', 'v', 'cellUrl', 'assignmentEpoch'], [])) {
    return null;
  }
  if (readString(map, 'type') !== 'relay-moved' || readNumber(map, 'v') !== 1) {
    return null;
  }
  const cellUrl = readString(map, 'cellUrl');
  if (cellUrl === null || !isCanonicalHttpsOrigin(cellUrl)) {
    return null;
  }
  const epoch = readEpochMs(map, 'assignmentEpoch');
  if (epoch === null) {
    return null;
  }
  const moved: RelayMoved = { cellUrl: cellUrl, assignmentEpoch: epoch };
  return moved;
}

export function isCanonicalHttpsOrigin(value: string): boolean {
  try {
    const parsed = url.URL.parseURL(value);
    return parsed.protocol === 'https:' && value === parsed.origin;
  } catch (error) {
    return false;
  }
}

/** 中继外层错误：code 为 relay-hello 拒绝码或 WebSocket 关闭码；rejectedByRelayHello 区分拒绝来源。 */
export class RelayOuterError extends Error {
  readonly code: number;
  readonly rejectedByRelayHello: boolean;
  readonly closeReason: string;
  readonly originKind: RelayOriginKind;

  constructor(
    code: number,
    rejectedByRelayHello?: boolean,
    closeReason?: string,
    originKind?: RelayOriginKind
  ) {
    super('relay_outer_' + code);
    this.name = 'RelayOuterError';
    this.code = code;
    this.rejectedByRelayHello = rejectedByRelayHello === true;
    this.closeReason = closeReason !== undefined ? closeReason : '';
    this.originKind = originKind !== undefined ? originKind : 'other';
  }
}

/** socket 到达的中继节点类别，仅用于诊断，不参与路由。 */
export function relayOriginKind(cellUrl: string, directorUrl?: string): RelayOriginKind {
  const host = hostOf(cellUrl);
  if (host === null) {
    return 'other';
  }
  if (directorUrl !== undefined && host === hostOf(directorUrl)) {
    return 'director';
  }
  const label = host.split('.')[0];
  if (label === 'edge') {
    return 'edge';
  }
  return isCellLabel(label) ? 'cell' : 'other';
}

/** 关闭原因只认精确的已知值（signed-out），其余视为普通文本。 */
export function relayHostCloseReasonFrom(value: string): string | null {
  return value === RELAY_HOST_CLOSE_REASON_SIGNED_OUT ? RELAY_HOST_CLOSE_REASON_SIGNED_OUT : null;
}

/** 只有 relay-hello 明确以 4401 拒绝才是这张凭据的裁决；裸 4401 关闭也可能是首帧超时。 */
export function isRelayExplicitCredentialRejection(error: Object | null): boolean {
  if (!(error instanceof RelayOuterError)) {
    return false;
  }
  const outer = error as RelayOuterError;
  return outer.rejectedByRelayHello && outer.code === RELAY_CLOSE_BAD_OUTER_CREDENTIAL;
}

/** 4404 在凭据通过之后才出现：主机离线，凭据本身有效。 */
export function isRelayHostOffline(error: Object | null): boolean {
  return error instanceof RelayOuterError && (error as RelayOuterError).code === RELAY_CLOSE_HOST_OFFLINE;
}

/** 1001 going away：服务端重启或移动端网络栈的常见关闭，不算凭据被拒。 */
export function isRelayGoingAway(error: Object | null): boolean {
  if (!(error instanceof RelayOuterError)) {
    return false;
  }
  const outer = error as RelayOuterError;
  return !outer.rejectedByRelayHello && outer.code === 1001;
}

function applyForwardedFlag(map: JsonMap, hello: RelayPhoneHello): RelayPhoneHello | null {
  if (map['e2eeHelloForwarded'] !== undefined) {
    const forwarded = readBoolean(map, 'e2eeHelloForwarded');
    if (forwarded === null) {
      return null;
    }
    hello.e2eeHelloForwarded = forwarded;
  }
  return hello;
}

function isCellLabel(label: string): boolean {
  let rest = label;
  if (rest.startsWith('relay-')) {
    rest = rest.substring('relay-'.length);
  }
  if (rest.length < 2 || rest.charAt(0) !== 'c') {
    return false;
  }
  for (let i = 1; i < rest.length; i++) {
    const code = rest.charCodeAt(i);
    if (code < 48 || code > 57) {
      return false;
    }
  }
  return true;
}

function hostOf(value?: string): string | null {
  if (value === undefined || value.length === 0) {
    return null;
  }
  try {
    return url.URL.parseURL(value).hostname.toLowerCase();
  } catch (error) {
    return null;
  }
}

function hasExactKeys(map: JsonMap, required: string[], optional: string[]): boolean {
  for (let i = 0; i < required.length; i++) {
    if (map[required[i]] === undefined) {
      return false;
    }
  }
  const keys = Object.keys(map);
  for (let i = 0; i < keys.length; i++) {
    const key = keys[i];
    if (required.indexOf(key) < 0 && optional.indexOf(key) < 0) {
      return false;
    }
  }
  return true;
}

function asJsonMap(value: Object | null | undefined): JsonMap | null {
  if (value === null || value === undefined || typeof value !== 'object' || Array.isArray(value)) {
    return null;
  }
  return value as JsonMap;
}

function readString(map: JsonMap, key: string): string | null {
  const value = map[key];
  return typeof value === 'string' ? value as string : null;
}

function readNumber(map: JsonMap, key: string): number | null {
  const value = map[key];
  return typeof value === 'number' && Number.isFinite(value as number) ? value as number : null;
}

function readBoolean(map: JsonMap, key: string): boolean | null {
  const value = map[key];
  return typeof value === 'boolean' ? value as boolean : null;
}

function readEpochMs(map: JsonMap, key: string): number | null {
  const value = readNumber(map, key);
  if (value === null || !Number.isInteger(value) || value < 0 || value > MAX_SAFE_INTEGER) {
    return null;
  }
  return value;
}
