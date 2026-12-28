/**
 * 中继续期凭据（relay resume credential）：对应共享 relay-credential-hash.ts 与 relay-resume-credential.ts。
 * 手机首次用二维码里的邀请令牌连上中继后，生成仅本机持有的 32 字节随机会话令牌，只把 SHA-256 哈希
 * 经主机 `pairing.provisionRelay` 提交，并以 `pairing.getEndpoints` 的已提交状态为准；之后重连用续期令牌，
 * 每次恢复再用 `pairing.getEndpoints` 确认续期。响应结构按共享 zod 契约逐字段校验。
 */

import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { encodeBase64, encodeUtf8 } from '../e2ee/e2ee-codec';
import { randomBytes as secureRandomBytes } from '../e2ee/e2ee-random';
import { isCanonicalHttpsOrigin, toBase64Url } from './relay-protocol';

const SHA256_ALGORITHM = 'SHA256';
const MAX_SAFE_INTEGER = 9007199254740991;
const BASE64_URL_ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-';

export interface RelayResumeMint {
  token: string;
  hash: string;
}

export interface PendingRelayResumeCredential {
  token: string;
  hash: string;
  reqId: string;
}

export interface RelayResumeEndpoint {
  v: 1;
  directorUrl: string;
  cellUrl: string;
  assignmentEpoch: number;
  relayHostId: string;
  e2eeFraming: 2;
}

export interface InstalledRelayResume {
  v: 1;
  reqId: string;
  authorizationMode: 'relay-basis' | 'authenticated-direct';
  currentVersion: number;
  resumeExpiresAt: number;
  graceExpiresAt?: number;
}

export interface DeviceCredentialInstallStatus {
  v: 1;
  reqId: string;
  state: 'not-found' | 'committed';
  result?: InstalledRelayResume;
}

export interface RelayResumeConfirmed {
  v: 1;
  reqId: string;
  currentVersion: number;
  acceptedAs: 'current' | 'grace';
  renewed: boolean;
  resumeExpiresAt: number;
  graceExpiresAt?: number;
}

export interface PairingGetEndpointsResult {
  v: 1;
  relay: RelayResumeEndpoint | null;
  installStatus?: DeviceCredentialInstallStatus;
  resumeConfirmation?: RelayResumeConfirmed;
}

export interface RelayResumeInstallResult {
  installed: InstalledRelayResume;
  relay: RelayResumeEndpoint;
}

/** 主机请求函数：直接传 `(method, params) => rpc.request(method, params)`。 */
export type RelayRpcRequest = (method: string, params?: Object | null) => Promise<Object | null>;

interface GetEndpointsParams {
  installReqId?: string;
  resumeConfirmReqId?: string;
}

interface ProvisionRelayParams {
  reqId: string;
  newResumeTokenHash: string;
  expectedCurrentHash?: string;
}

type JsonMap = Record<string, Object | null>;

/** 对令牌文本（不是解码后字节）做 SHA-256，再转无填充 Base64URL，与中继存储的摘要一致。 */
export function hashRelayCredential(token: string): string {
  const md = cryptoFramework.createMd(SHA256_ALGORITHM);
  const input: cryptoFramework.DataBlob = { data: encodeUtf8(token) };
  md.updateSync(input);
  const digest = md.digestSync().data;
  return toBase64Url(encodeBase64(digest));
}

/** 生成一个 32 字节随机续期令牌及其哈希；只有哈希离开本机。 */
export function mintRelayResumeCredential(random?: (length: number) => Uint8Array): RelayResumeMint {
  const bytes = random !== undefined ? random(32) : secureRandomBytes(32);
  const token = toBase64Url(encodeBase64(bytes));
  const minted: RelayResumeMint = { token: token, hash: hashRelayCredential(token) };
  return minted;
}

/**
 * 用稳定 reqId 幂等安装续期凭据：先查已提交状态；未提交则提交并复查，只有主机返回的
 * committed 结果与提交结果一致才算成功，提交回包本身不作为凭据生效依据。
 */
export async function installRelayResumeCredential(
  request: RelayRpcRequest,
  pending: PendingRelayResumeCredential,
  expectedCurrentHash?: string
): Promise<RelayResumeInstallResult> {
  let endpoints = await readEndpoints(request, { installReqId: pending.reqId });
  if (endpoints.installStatus === undefined || endpoints.installStatus.state !== 'committed') {
    const provisionParams: ProvisionRelayParams = {
      reqId: pending.reqId,
      newResumeTokenHash: pending.hash
    };
    if (expectedCurrentHash !== undefined) {
      provisionParams.expectedCurrentHash = expectedCurrentHash;
    }
    const installedResult = await request('pairing.provisionRelay', provisionParams);
    const installed = parseInstalledRelayResume(installedResult);
    if (installed === null) {
      throw new Error('invalid relay credential install result');
    }
    endpoints = await readEndpoints(request, { installReqId: pending.reqId });
    const status = endpoints.installStatus;
    if (status === undefined || status.state !== 'committed' || status.result === undefined ||
      !sameInstalled(status.result, installed)) {
      throw new Error('relay resume credential was not authoritatively committed');
    }
  }
  if (endpoints.relay === null || endpoints.installStatus === undefined ||
    endpoints.installStatus.state !== 'committed' || endpoints.installStatus.result === undefined) {
    throw new Error('relay resume credential endpoint state missing');
  }
  const result: RelayResumeInstallResult = {
    installed: endpoints.installStatus.result,
    relay: endpoints.relay
  };
  return result;
}

/** 续期凭据连上主机后确认，主机据此续期其有效期。 */
export async function confirmRelayResume(
  request: RelayRpcRequest,
  resumeConfirmReqId: string,
  relayHostId: string
): Promise<RelayResumeConfirmed> {
  const endpoints = await readEndpoints(request, { resumeConfirmReqId: resumeConfirmReqId });
  if (endpoints.resumeConfirmation === undefined || endpoints.relay === null ||
    endpoints.relay.relayHostId !== relayHostId) {
    throw new Error('relay resume confirmation missing');
  }
  return endpoints.resumeConfirmation;
}

export function parsePairingGetEndpointsResult(value: Object | null | undefined): PairingGetEndpointsResult | null {
  const map = asJsonMap(value);
  if (map === null || readNumber(map, 'v') !== 1) {
    return null;
  }
  if (map['relay'] === undefined) {
    return null;
  }
  let relay: RelayResumeEndpoint | null = null;
  if (map['relay'] !== null) {
    relay = parseRelayResumeEndpoint(map['relay']);
    if (relay === null) {
      return null;
    }
  }
  const result: PairingGetEndpointsResult = { v: 1, relay: relay };
  if (map['installStatus'] !== undefined) {
    const status = parseInstallStatus(map['installStatus']);
    if (status === null) {
      return null;
    }
    result.installStatus = status;
  }
  if (map['resumeConfirmation'] !== undefined) {
    const confirmed = parseResumeConfirmed(map['resumeConfirmation']);
    if (confirmed === null) {
      return null;
    }
    result.resumeConfirmation = confirmed;
  }
  return result;
}

async function readEndpoints(
  request: RelayRpcRequest,
  params: GetEndpointsParams
): Promise<PairingGetEndpointsResult> {
  const raw = await request('pairing.getEndpoints', params);
  const parsed = parsePairingGetEndpointsResult(raw);
  if (parsed === null) {
    throw new Error('invalid pairing endpoint result');
  }
  return parsed;
}

function parseInstalledRelayResume(value: Object | null | undefined): InstalledRelayResume | null {
  const map = asJsonMap(value);
  if (map === null || !hasExactKeys(map, ['v', 'reqId', 'authorizationMode', 'currentVersion', 'resumeExpiresAt'],
    ['graceExpiresAt'])) {
    return null;
  }
  if (readNumber(map, 'v') !== 1) {
    return null;
  }
  const reqId = readNonEmptyString(map, 'reqId');
  const mode = readString(map, 'authorizationMode');
  const version = readPositiveInt(map, 'currentVersion');
  const resumeExpiresAt = readEpochMs(map, 'resumeExpiresAt');
  if (reqId === null || (mode !== 'relay-basis' && mode !== 'authenticated-direct') ||
    version === null || resumeExpiresAt === null) {
    return null;
  }
  const installed: InstalledRelayResume = {
    v: 1,
    reqId: reqId,
    authorizationMode: mode,
    currentVersion: version,
    resumeExpiresAt: resumeExpiresAt
  };
  if (map['graceExpiresAt'] !== undefined) {
    const grace = readEpochMs(map, 'graceExpiresAt');
    if (grace === null) {
      return null;
    }
    installed.graceExpiresAt = grace;
  }
  return installed;
}

function parseRelayResumeEndpoint(value: Object | null | undefined): RelayResumeEndpoint | null {
  const map = asJsonMap(value);
  if (map === null || !hasExactKeys(map,
    ['v', 'directorUrl', 'cellUrl', 'assignmentEpoch', 'relayHostId', 'e2eeFraming'], [])) {
    return null;
  }
  if (readNumber(map, 'v') !== 1 || readNumber(map, 'e2eeFraming') !== 2) {
    return null;
  }
  const directorUrl = readString(map, 'directorUrl');
  const cellUrl = readString(map, 'cellUrl');
  const assignmentEpoch = readEpochMs(map, 'assignmentEpoch');
  const relayHostId = readString(map, 'relayHostId');
  if (directorUrl === null || !isCanonicalHttpsOrigin(directorUrl)) {
    return null;
  }
  if (cellUrl === null || !isCanonicalHttpsOrigin(cellUrl)) {
    return null;
  }
  if (assignmentEpoch === null || relayHostId === null || !isBase64UrlExact(relayHostId, 16)) {
    return null;
  }
  const endpoint: RelayResumeEndpoint = {
    v: 1,
    directorUrl: directorUrl,
    cellUrl: cellUrl,
    assignmentEpoch: assignmentEpoch,
    relayHostId: relayHostId,
    e2eeFraming: 2
  };
  return endpoint;
}

function parseInstallStatus(value: Object | null | undefined): DeviceCredentialInstallStatus | null {
  const map = asJsonMap(value);
  if (map === null || readNumber(map, 'v') !== 1) {
    return null;
  }
  const reqId = readNonEmptyString(map, 'reqId');
  const state = readString(map, 'state');
  if (reqId === null || (state !== 'not-found' && state !== 'committed')) {
    return null;
  }
  if (state === 'not-found') {
    if (!hasExactKeys(map, ['v', 'reqId', 'state'], [])) {
      return null;
    }
    const notFound: DeviceCredentialInstallStatus = {
      v: 1,
      reqId: reqId,
      state: 'not-found'
    };
    return notFound;
  }
  if (!hasExactKeys(map, ['v', 'reqId', 'state', 'result'], [])) {
    return null;
  }
  const installed = parseInstalledRelayResume(map['result']);
  if (installed === null) {
    return null;
  }
  const committed: DeviceCredentialInstallStatus = {
    v: 1,
    reqId: reqId,
    state: 'committed',
    result: installed
  };
  return committed;
}

function parseResumeConfirmed(value: Object | null | undefined): RelayResumeConfirmed | null {
  const map = asJsonMap(value);
  if (map === null || !hasExactKeys(map,
    ['v', 'reqId', 'currentVersion', 'acceptedAs', 'renewed', 'resumeExpiresAt'], ['graceExpiresAt'])) {
    return null;
  }
  if (readNumber(map, 'v') !== 1) {
    return null;
  }
  const reqId = readNonEmptyString(map, 'reqId');
  const version = readPositiveInt(map, 'currentVersion');
  const acceptedAs = readString(map, 'acceptedAs');
  const renewed = readBoolean(map, 'renewed');
  const resumeExpiresAt = readEpochMs(map, 'resumeExpiresAt');
  if (reqId === null || version === null || (acceptedAs !== 'current' && acceptedAs !== 'grace') ||
    renewed === null || resumeExpiresAt === null) {
    return null;
  }
  const confirmed: RelayResumeConfirmed = {
    v: 1,
    reqId: reqId,
    currentVersion: version,
    acceptedAs: acceptedAs,
    renewed: renewed,
    resumeExpiresAt: resumeExpiresAt
  };
  if (map['graceExpiresAt'] !== undefined) {
    const grace = readEpochMs(map, 'graceExpiresAt');
    if (grace === null) {
      return null;
    }
    confirmed.graceExpiresAt = grace;
  }
  return confirmed;
}

function sameInstalled(a: InstalledRelayResume, b: InstalledRelayResume): boolean {
  const graceA = a.graceExpiresAt !== undefined ? a.graceExpiresAt : -1;
  const graceB = b.graceExpiresAt !== undefined ? b.graceExpiresAt : -1;
  return a.v === b.v && a.reqId === b.reqId && a.authorizationMode === b.authorizationMode &&
    a.currentVersion === b.currentVersion && a.resumeExpiresAt === b.resumeExpiresAt && graceA === graceB;
}

function isBase64UrlExact(value: string, length: number): boolean {
  if (value.length !== length) {
    return false;
  }
  for (let i = 0; i < value.length; i++) {
    if (BASE64_URL_ALPHABET.indexOf(value.charAt(i)) < 0) {
      return false;
    }
  }
  return true;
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

function readNonEmptyString(map: JsonMap, key: string): string | null {
  const value = readString(map, key);
  return value !== null && value.length > 0 ? value : null;
}

function readNumber(map: JsonMap, key: string): number | null {
  const value = map[key];
  return typeof value === 'number' && Number.isFinite(value as number) ? value as number : null;
}

function readBoolean(map: JsonMap, key: string): boolean | null {
  const value = map[key];
  return typeof value === 'boolean' ? value as boolean : null;
}

function readPositiveInt(map: JsonMap, key: string): number | null {
  const value = readNumber(map, key);
  if (value === null || !Number.isInteger(value) || value <= 0 || value > MAX_SAFE_INTEGER) {
    return null;
  }
  return value;
}

function readEpochMs(map: JsonMap, key: string): number | null {
  const value = readNumber(map, key);
  if (value === null || !Number.isInteger(value) || value < 0 || value > MAX_SAFE_INTEGER) {
    return null;
  }
  return value;
}
