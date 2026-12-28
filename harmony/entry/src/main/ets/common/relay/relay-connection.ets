/**
 * 中继连接适配器（relay connection）：把 RelayE2eeLink 适配成连接监督器需要的 SupervisedConnection。
 * 每次重试由工厂按当前凭据（邀请或续期）新建一条连接；终态失败统一经 events.onError 上报，
 * 保留 RelayOuterError 的类型化关闭码供上层区分凭据被拒（4401）与主机离线（4404）。
 */

import {
  SupervisedConnection,
  SupervisedConnectionEvents
} from '../transport/direct-connection-supervisor';
import { RelayE2eeLink, RelayE2eeLinkOptions } from './relay-e2ee-link';
import { RelayEndpoint } from './relay-protocol';
import { RelayLinkSocketFactory } from './relay-socket';

export interface RelayConnectionConfig {
  endpoint: RelayEndpoint;
  credential: string;
  credentialKind: 'invite' | 'resume';
  deviceToken: string;
  desktopPublicKeyB64: string;
  connectTimeoutMs?: number;
  createSocket?: RelayLinkSocketFactory;
}

export class RelayConnection implements SupervisedConnection {
  private readonly link: RelayE2eeLink;

  constructor(config: RelayConnectionConfig, events: SupervisedConnectionEvents) {
    const options: RelayE2eeLinkOptions = {
      endpoint: config.endpoint,
      credential: config.credential,
      expectedCredentialKind: config.credentialKind,
      deviceToken: config.deviceToken,
      desktopPublicKeyB64: config.desktopPublicKeyB64,
      onText: events.onText,
      onBinary: events.onBinary,
      onError: events.onError
    };
    if (config.connectTimeoutMs !== undefined) {
      options.connectTimeoutMs = config.connectTimeoutMs;
    }
    if (config.createSocket !== undefined) {
      options.createSocket = config.createSocket;
    }
    this.link = new RelayE2eeLink(options);
  }

  connect(): Promise<void> {
    return this.link.connect();
  }

  isAuthenticated(): boolean {
    return this.link.isAuthenticated();
  }

  sendText(plaintext: string): boolean {
    return this.link.sendText(plaintext);
  }

  close(): void {
    this.link.close();
  }
}
