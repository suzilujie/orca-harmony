/**
 * 配对信息存储（pairing store）：保存已配对的桌面主机连接参数（endpoint、设备令牌、主机公钥、配对设备 ID）。
 * 数据以 JSON 字符串放在键值后端；读取时逐字段校验，字段缺失或格式非法一律视为未配对。
 */

import { KeyValueBackend } from './kv-backend';

export interface PairedHost {
  endpoint: string;
  deviceToken: string;
  hostPublicKeyB64: string;
  pairedDeviceId: string;
  savedAt: number;
}

const DEFAULT_KEY = 'paired-host-v1';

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
    return {
      endpoint: endpoint,
      deviceToken: deviceToken,
      hostPublicKeyB64: hostPublicKeyB64,
      pairedDeviceId: pairedDeviceId,
      savedAt: savedAt
    };
  }

  save(host: PairedHost): void {
    const record: PairedHost = {
      endpoint: host.endpoint,
      deviceToken: host.deviceToken,
      hostPublicKeyB64: host.hostPublicKeyB64,
      pairedDeviceId: host.pairedDeviceId,
      savedAt: host.savedAt
    };
    this.backend.set(this.key, JSON.stringify(record));
  }

  clear(): void {
    this.backend.remove(this.key);
  }
}
