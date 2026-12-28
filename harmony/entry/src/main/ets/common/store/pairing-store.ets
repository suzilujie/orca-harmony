/**
 * 配对信息存储（pairing store）：保存已配对的桌面主机连接参数（endpoint、设备令牌、主机公钥、配对设备 ID）。
 * 数据以 JSON 字符串放在键值后端；读取时逐字段校验，字段缺失或格式非法一律视为未配对。
 * 中继主机额外保存中继续期凭据（relayResume）与配对时的临时邀请（relayInvite 只在内存传递，不落盘）。
 */

import { KeyValueBackend } from './kv-backend';

export interface PairedRelayEndpoint {
  relayHostId: string;
  cellUrl: string;
  directorUrl: string;
  assignmentEpoch: number;
}

export interface RelayResumeCredentialRecord {
  token: string;
  hash: string;
  version: number;
  expiresAt: number;
}

export interface RelayInviteRecord {
  token: string;
  expiresAt: number;
}

export interface PairedHost {
  endpoint: string;
  deviceToken: string;
  hostPublicKeyB64: string;
  pairedDeviceId: string;
  savedAt: number;
  relay?: PairedRelayEndpoint;
  relayInvite?: RelayInviteRecord;
  relayResume?: RelayResumeCredentialRecord;
}

const DEFAULT_KEY = 'paired-host-v1';
const MAX_SAFE_INTEGER = 9007199254740991;

type JsonMap = Record<string, Object | null>;

function asJsonMap(value: Object | null): JsonMap | null {
  if (value === null || typeof value !== 'object' || Array.isArray(value)) {
    return null;
  }
  return value as JsonMap;
}

function readNonEmptyString(map: JsonMap, key: string): string | null {
  const value = map[key];
  return typeof value === 'string' && (value as string).length > 0 ? value as string : null;
}

function readPositiveInt(map: JsonMap, key: string): number | null {
  const value = map[key];
  if (typeof value !== 'number') {
    return null;
  }
  const n = value as number;
  return Number.isInteger(n) && n > 0 && n <= MAX_SAFE_INTEGER ? n : null;
}

function readNonNegativeInt(map: JsonMap, key: string): number | null {
  const value = map[key];
  if (typeof value !== 'number') {
    return null;
  }
  const n = value as number;
  return Number.isInteger(n) && n >= 0 && n <= MAX_SAFE_INTEGER ? n : null;
}

function parseRelayEndpoint(value: Object | null | undefined): PairedRelayEndpoint | null {
  if (value === null || value === undefined) {
    return null;
  }
  const map = asJsonMap(value);
  if (map === null) {
    return null;
  }
  const relayHostId = readNonEmptyString(map, 'relayHostId');
  const cellUrl = readNonEmptyString(map, 'cellUrl');
  const directorUrl = readNonEmptyString(map, 'directorUrl');
  const assignmentEpoch = readNonNegativeInt(map, 'assignmentEpoch');
  if (relayHostId === null || cellUrl === null || directorUrl === null || assignmentEpoch === null) {
    return null;
  }
  const relay: PairedRelayEndpoint = {
    relayHostId: relayHostId,
    cellUrl: cellUrl,
    directorUrl: directorUrl,
    assignmentEpoch: assignmentEpoch
  };
  return relay;
}

function parseRelayResume(value: Object | null | undefined): RelayResumeCredentialRecord | null {
  if (value === null || value === undefined) {
    return null;
  }
  const map = asJsonMap(value);
  if (map === null) {
    return null;
  }
  const token = readNonEmptyString(map, 'token');
  const hash = readNonEmptyString(map, 'hash');
  const version = readPositiveInt(map, 'version');
  const expiresAt = readNonNegativeInt(map, 'expiresAt');
  if (token === null || hash === null || version === null || expiresAt === null) {
    return null;
  }
  const resume: RelayResumeCredentialRecord = {
    token: token,
    hash: hash,
    version: version,
    expiresAt: expiresAt
  };
  return resume;
}

export class PairingStore {
  private readonly backend: KeyValueBackend;
  private readonly key: string;

  constructor(backend: KeyValueBackend, key?: string) {
    this.backend = backend;
    this.key = key !== undefined ? key : DEFAULT_KEY;
  }

  load(): PairedHost | null {
    const raw = this.backend.get(this.key);
    if (raw === null) {
      return null;
    }
    let parsed: Object | null = null;
    try {
      parsed = JSON.parse(raw) as Object | null;
    } catch (error) {
      return null;
    }
    const map = asJsonMap(parsed);
    if (map === null) {
      return null;
    }
    const endpoint = readNonEmptyString(map, 'endpoint');
    const deviceToken = readNonEmptyString(map, 'deviceToken');
    const hostPublicKeyB64 = readNonEmptyString(map, 'hostPublicKeyB64');
    if (endpoint === null || deviceToken === null || hostPublicKeyB64 === null) {
      return null;
    }
    const pairedDeviceIdValue = map['pairedDeviceId'];
    const pairedDeviceId = typeof pairedDeviceIdValue === 'string' ? pairedDeviceIdValue as string : '';
    const savedAtValue = map['savedAt'];
    const savedAt = typeof savedAtValue === 'number' && Number.isFinite(savedAtValue as number)
      ? savedAtValue as number
      : 0;
    const host: PairedHost = {
      endpoint: endpoint,
      deviceToken: deviceToken,
      hostPublicKeyB64: hostPublicKeyB64,
      pairedDeviceId: pairedDeviceId,
      savedAt: savedAt
    };
    // 中继字段是可选扩展：任一字段非法只丢弃中继信息，不影响直连主体。
    const relay = parseRelayEndpoint(map['relay']);
    if (relay !== null) {
      host.relay = relay;
      const resume = parseRelayResume(map['relayResume']);
      if (resume !== null) {
        host.relayResume = resume;
      }
    }
    return host;
  }

  save(host: PairedHost): void {
    const record: PairedHost = {
      endpoint: host.endpoint,
      deviceToken: host.deviceToken,
      hostPublicKeyB64: host.hostPublicKeyB64,
      pairedDeviceId: host.pairedDeviceId,
      savedAt: host.savedAt
    };
    if (host.relay !== undefined) {
      const relay: PairedRelayEndpoint = {
        relayHostId: host.relay.relayHostId,
        cellUrl: host.relay.cellUrl,
        directorUrl: host.relay.directorUrl,
        assignmentEpoch: host.relay.assignmentEpoch
      };
      record.relay = relay;
      if (host.relayResume !== undefined) {
        const resume: RelayResumeCredentialRecord = {
          token: host.relayResume.token,
          hash: host.relayResume.hash,
          version: host.relayResume.version,
          expiresAt: host.relayResume.expiresAt
        };
        record.relayResume = resume;
      }
    }
    // relayInvite 只在配对当次内存中传递，不写入本地存储。
    this.backend.set(this.key, JSON.stringify(record));
  }

  clear(): void {
    this.backend.remove(this.key);
  }
}
