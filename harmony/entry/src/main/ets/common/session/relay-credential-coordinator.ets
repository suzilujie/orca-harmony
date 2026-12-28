/**
 * 中继凭据协调器（relay credential coordinator）：连接建立后的凭据记账。
 * 用邀请凭据连上后，生成本机 32 字节续期令牌，经 `pairing.getEndpoints` / `pairing.provisionRelay` 幂等安装，
 * 只有主机权威提交的结果才落盘；之后用续期凭据连上时调 `pairing.getEndpoints` 带 `resumeConfirmReqId` 确认续期。
 * 记账失败只回调 onError，不打断已建立的会话；连接换代或销毁后迟到的结果直接丢弃。
 */

import { encodeBase64 } from '../e2ee/e2ee-codec';
import { randomBytes as secureRandomBytes } from '../e2ee/e2ee-random';
import { toBase64Url } from '../relay/relay-protocol';
import {
  PendingRelayResumeCredential,
  RelayRpcRequest,
  confirmRelayResume,
  installRelayResumeCredential,
  mintRelayResumeCredential
} from '../relay/relay-credential';
import { PairedHost, RelayResumeCredentialRecord } from '../store/pairing-store';
import { RelayCredentialSelection } from './relay-session';

export interface RelayCredentialCoordinatorOptions {
  random?: (length: number) => Uint8Array;
  onCredentialPersisted?: (credential: RelayResumeCredentialRecord) => void;
  onError?: (error: Error) => void;
}

function asError(value: Object | null): Error {
  if (value instanceof Error) {
    return value as Error;
  }
  return new Error('relay credential operation failed');
}

export class RelayCredentialCoordinator {
  private readonly random: (length: number) => Uint8Array;
  private readonly onCredentialPersisted: ((credential: RelayResumeCredentialRecord) => void) | null;
  private readonly onError: ((error: Error) => void) | null;
  private generation: number = 0;
  private disposed: boolean = false;

  constructor(options?: RelayCredentialCoordinatorOptions) {
    this.random = options !== undefined && options.random !== undefined
      ? options.random
      : secureRandomBytes;
    this.onCredentialPersisted = options !== undefined && options.onCredentialPersisted !== undefined
      ? options.onCredentialPersisted
      : null;
    this.onError = options !== undefined && options.onError !== undefined ? options.onError : null;
  }

  /** 丢弃在途记账结果：连接掉线或手动停止时调用，不永久失效。 */
  cancelPending(): void {
    this.generation += 1;
  }

  dispose(): void {
    this.disposed = true;
    this.generation += 1;
  }

  /**
   * 连接建立后调用：invite 凭据安装续期凭据，resume 凭据确认续期并回写到期时间。
   * 返回写入的凭据记录（已回调 onCredentialPersisted）；失败或已过期返回 null，不抛错。
   */
  async handleConnected(
    request: RelayRpcRequest,
    host: PairedHost,
    selection: RelayCredentialSelection
  ): Promise<RelayResumeCredentialRecord | null> {
    if (this.disposed || host.relay === undefined) {
      return null;
    }
    this.generation += 1;
    const gen = this.generation;
    try {
      const record = selection.kind === 'invite'
        ? await this.installWithInvite(request, selection.token)
        : await this.confirmWithResume(request, host, selection.token);
      if (this.disposed || gen !== this.generation || record === null) {
        return null;
      }
      if (this.onCredentialPersisted !== null) {
        this.onCredentialPersisted(record);
      }
      return record;
    } catch (error) {
      if (!this.disposed && gen === this.generation && this.onError !== null) {
        this.onError(asError(error as Object | null));
      }
      return null;
    }
  }

  private async installWithInvite(
    request: RelayRpcRequest,
    inviteToken: string
  ): Promise<RelayResumeCredentialRecord | null> {
    if (inviteToken.length === 0) {
      return null;
    }
    const minted = mintRelayResumeCredential(this.random);
    const pending: PendingRelayResumeCredential = {
      token: minted.token,
      hash: minted.hash,
      reqId: 'install-' + this.randomId()
    };
    const result = await installRelayResumeCredential(request, pending);
    const record: RelayResumeCredentialRecord = {
      token: pending.token,
      hash: pending.hash,
      version: result.installed.currentVersion,
      expiresAt: result.installed.resumeExpiresAt
    };
    return record;
  }

  private async confirmWithResume(
    request: RelayRpcRequest,
    host: PairedHost,
    resumeToken: string
  ): Promise<RelayResumeCredentialRecord | null> {
    const relay = host.relay;
    const existing = host.relayResume;
    if (relay === undefined || existing === undefined || existing.token !== resumeToken) {
      return null;
    }
    const confirmed = await confirmRelayResume(request, 'confirm-' + this.randomId(), relay.relayHostId);
    const record: RelayResumeCredentialRecord = {
      token: existing.token,
      hash: existing.hash,
      version: confirmed.currentVersion,
      expiresAt: confirmed.resumeExpiresAt
    };
    return record;
  }

  private randomId(): string {
    const bytes = this.random(16);
    return toBase64Url(encodeBase64(bytes));
  }
}
