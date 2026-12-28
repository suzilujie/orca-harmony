/**
 * 中继会话接入（relay session）：把中继配对主机接到连接监督器需要的连接工厂上。
 * 凭据选择：本地已有续期凭据（relayResume）时优先用 resume，否则用本次配对的临时邀请（relayInvite），
 * 邀请过期或缺失抛 RelayCredentialUnavailableError；另提供 director 尽力解析与中继外层错误文案。
 */

import { PairingRelayOffer } from '../pairing/pairing-code';
import {
  RelayOuterError,
  RELAY_CLOSE_DRAINING,
  RELAY_CLOSE_HOST_OFFLINE,
  RELAY_CLOSE_LIMIT_EXCEEDED,
  RELAY_CLOSE_PEER_DROPPED,
  RELAY_CLOSE_WRONG_CELL,
  isRelayExplicitCredentialRejection
} from '../relay/relay-protocol';
import { RelayConnection, RelayConnectionConfig } from '../relay/relay-connection';
import { RelayEndpoint } from '../relay/relay-protocol';
import { resolvePairingInviteThroughDirector } from '../relay/relay-director';
import { PairedHost, PairedRelayEndpoint } from '../store/pairing-store';
import {
  SupervisedConnection,
  SupervisedConnectionEvents
} from '../transport/direct-connection-supervisor';

export interface RelayCredentialSelection {
  kind: 'invite' | 'resume';
  token: string;
}

/** 每次新建连接前由工厂写入，供 SessionController 在 connected 回调里知道本次用的是哪种凭据。 */
export interface RelayDialState {
  kind: 'invite' | 'resume' | null;
  token: string | null;
}

export type RelayConnectionFactory = (
  events: SupervisedConnectionEvents,
  host: PairedHost
) => SupervisedConnection;

export interface RelaySessionFactoryOptions {
  connectTimeoutMs?: number;
  now?: () => number;
}

export class RelayCredentialUnavailableError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'RelayCredentialUnavailableError';
  }
}

/** 选择本次连接所用中继凭据：续期凭据优先，其次未过期的配对邀请。 */
export function selectRelayCredential(host: PairedHost, nowMs: number): RelayCredentialSelection {
  if (host.relay === undefined) {
    throw new RelayCredentialUnavailableError('当前主机没有中继配置');
  }
  const resume = host.relayResume;
  if (resume !== undefined && resume.token.length > 0) {
    const selection: RelayCredentialSelection = { kind: 'resume', token: resume.token };
    return selection;
  }
  const invite = host.relayInvite;
  if (invite !== undefined && invite.token.length > 0) {
    if (invite.expiresAt <= nowMs) {
      throw new RelayCredentialUnavailableError('配对邀请已过期，请在电脑端重新生成配对码');
    }
    const selection: RelayCredentialSelection = { kind: 'invite', token: invite.token };
    return selection;
  }
  throw new RelayCredentialUnavailableError('没有可用的中继凭据，请重新配对');
}

/** 建一个按当前 host 快照选凭据的中继连接工厂；每次尝试都会重新读取凭据。 */
export function createRelayConnectionFactory(
  readHost: () => PairedHost,
  dialState: RelayDialState,
  options?: RelaySessionFactoryOptions
): RelayConnectionFactory {
  const now = options !== undefined && options.now !== undefined ? options.now : (): number => Date.now();
  return (events: SupervisedConnectionEvents, _host: PairedHost): SupervisedConnection => {
    const host = readHost();
    const relay = host.relay;
    if (relay === undefined) {
      throw new RelayCredentialUnavailableError('当前主机没有中继配置');
    }
    const selection = selectRelayCredential(host, now());
    dialState.kind = selection.kind;
    dialState.token = selection.token;
    const endpoint: RelayEndpoint = {
      cellUrl: relay.cellUrl,
      relayHostId: relay.relayHostId,
      directorUrl: relay.directorUrl
    };
    const config: RelayConnectionConfig = {
      endpoint: endpoint,
      credential: selection.token,
      credentialKind: selection.kind,
      deviceToken: host.deviceToken,
      desktopPublicKeyB64: host.hostPublicKeyB64
    };
    if (options !== undefined && options.connectTimeoutMs !== undefined) {
      config.connectTimeoutMs = options.connectTimeoutMs;
    }
    return new RelayConnection(config, events);
  };
}

/**
 * 配对时用 director 解析邀请的最新 cell：成功且 assignmentEpoch 更大时更新 relay 端点；
 * 任何失败（超时、未迁移、响应非法）都回落到配对码里的原端点，不阻塞配对。
 */
export async function refineRelayEndpointWithDirector(host: PairedHost): Promise<PairedHost> {
  const relay = host.relay;
  const invite = host.relayInvite;
  if (relay === undefined || invite === undefined) {
    return host;
  }
  const offer: PairingRelayOffer = {
    v: 1,
    directorUrl: relay.directorUrl,
    cellUrl: relay.cellUrl,
    assignmentEpoch: relay.assignmentEpoch,
    relayHostId: relay.relayHostId,
    inviteToken: invite.token,
    e2eeFraming: 2,
    inviteExpiresAt: invite.expiresAt
  };
  let movedCell: string | null = null;
  let movedEpoch = 0;
  try {
    const resolved = await resolvePairingInviteThroughDirector({ relay: offer });
    movedCell = resolved.cellUrl;
    movedEpoch = resolved.assignmentEpoch;
  } catch (error) {
    return host;
  }
  if (movedCell === null) {
    return host;
  }
  const updatedRelay: PairedRelayEndpoint = {
    relayHostId: relay.relayHostId,
    cellUrl: movedCell,
    directorUrl: relay.directorUrl,
    assignmentEpoch: movedEpoch
  };
  const updated: PairedHost = {
    endpoint: host.endpoint,
    deviceToken: host.deviceToken,
    hostPublicKeyB64: host.hostPublicKeyB64,
    pairedDeviceId: host.pairedDeviceId,
    savedAt: host.savedAt,
    relay: updatedRelay,
    relayInvite: invite
  };
  if (host.relayResume !== undefined) {
    updated.relayResume = host.relayResume;
  }
  return updated;
}

/** 中继直接拒绝凭据（relay-hello 拒答 4401）：重试无意义，应停止重连并提示重新配对。 */
export function isRelayCredentialRejection(error: Object | null): boolean {
  return isRelayExplicitCredentialRejection(error);
}

/** 把中继外层错误翻成用户能看懂的中文说明；非中继错误返回 null。 */
export function describeRelayError(error: Object | null): string | null {
  if (error === null || !(error instanceof RelayOuterError)) {
    return null;
  }
  const outer = error as RelayOuterError;
  if (isRelayExplicitCredentialRejection(outer)) {
    return '中继凭据被拒绝，请重新配对';
  }
  if (outer.code === RELAY_CLOSE_HOST_OFFLINE) {
    return '桌面端离线，请确认电脑端应用已打开';
  }
  if (outer.code === RELAY_CLOSE_WRONG_CELL) {
    return '主机已迁移到其他中继节点，请重新配对';
  }
  if (outer.code === RELAY_CLOSE_PEER_DROPPED) {
    return '与桌面端的连接已中断，正在重连';
  }
  if (outer.code === RELAY_CLOSE_LIMIT_EXCEEDED) {
    return '中继连接数超过上限，稍后重试';
  }
  if (outer.code === RELAY_CLOSE_DRAINING) {
    return '中继节点正在维护，稍后重试';
  }
  return null;
}
