/**
 * 中继 E2EE 连接（relay E2EE link）：对应共享 relay-e2ee-link.ts。
 * 流程：带 Authorization: Bearer <凭据> 与 x-orca-e2ee-hello 头升级 WebSocket，
 * open 后发 relay-auth 明文帧；收到明文 relay-hello 后（若未被中继提前转发 e2ee_hello）启动
 * E2EE v2 hello/ready/auth；认证后文本与二进制帧都走 E2EE 加密信道。
 * 与共享差异：仅支持手机 token 凭据与 aes-256-gcm；发送动作要求先显式 connect()。
 */

import { HARMONY_PAIRED_E2EE_PRIMITIVES } from '../e2ee/paired-e2ee-primitives';
import {
  createPairedE2EEV2ClientHandshake,
  PairedE2EEV2ClientHandshake,
  PairedE2EEV2ClientHandshakeArgs
} from '../e2ee/e2ee-v2-handshake';
import { PairedE2EEKeyPair } from '../e2ee/e2ee-x25519';
import {
  PairedE2EEV2InflatedFrame,
  PairedE2EEV2PhysicalChannel,
  PairedE2EEV2PhysicalChannelArgs
} from '../e2ee/e2ee-v2-physical-channel';
import {
  COMPRESSED_FRAMES_CLIENT_CAPABILITY,
  inflateCompressedFrame
} from '../e2ee/e2ee-compressed-frame';
import { encodeBase64, encodeUtf8 } from '../e2ee/e2ee-codec';
import {
  RelayEndpoint,
  RelayOriginKind,
  RelayOuterError,
  RelayPhoneHello,
  encodeRelayPhoneAuthHeader,
  parseRelayPhoneHelloText,
  relayConnectWebSocketUrl,
  relayHostCloseReasonFrom,
  relayOriginKind,
  toBase64Url
} from './relay-protocol';
import {
  RelayLinkSocket,
  RelayLinkSocketFactory,
  RelaySocketEvents,
  createHarmonyRelaySocket
} from './relay-socket';

export interface RelayE2eeLinkOptions {
  endpoint: RelayEndpoint;
  credential: string;
  expectedCredentialKind: 'invite' | 'resume';
  deviceToken: string;
  desktopPublicKeyB64: string;
  clientCapabilities?: string[];
  v2TokenCapabilities?: boolean;
  // 仅供测试注入固定密钥与 nonce，生成可复现的握手向量。
  clientKeyPair?: PairedE2EEKeyPair;
  clientNonce?: Uint8Array;
  connectTimeoutMs?: number;
  createSocket?: RelayLinkSocketFactory;
  onOpen?: () => void;
  onHello?: (hello: RelayPhoneHello) => boolean;
  onHostCloseReason?: (reason: string) => void;
  onReadyAccepted?: () => void;
  onAuthenticated?: () => void;
  onText?: (plaintext: string) => void;
  onBinary?: (payload: Uint8Array) => void;
  onError?: (error: Error) => void;
}

interface RelayAuthFrame {
  type: string;
  v: number;
  mode: string;
  credential: string;
}

const DEFAULT_CONNECT_TIMEOUT_MS = 15000;
// 与共享一致：relay-hello 拒绝后等 close 给出原因，给丢失 close 的情况设上限。
const RELAY_ERROR_CLOSE_GRACE_MS = 250;

export class RelayE2eeLink {
  private readonly options: RelayE2eeLinkOptions;
  private readonly handshake: PairedE2EEV2ClientHandshake;
  private readonly socket: RelayLinkSocket;
  private readonly channel: PairedE2EEV2PhysicalChannel;
  private readonly originKind: RelayOriginKind;
  private outerReady: boolean = false;
  private authenticated: boolean = false;
  private connectStarted: boolean = false;
  private closed: boolean = false;
  private rejectedHelloCode: number | null = null;
  private connectResolve: (() => void) | null = null;
  private connectReject: ((error: Error) => void) | null = null;
  private connectTimer: number | null = null;
  private closeGraceTimer: number | null = null;

  constructor(options: RelayE2eeLinkOptions) {
    this.options = options;
    this.originKind = relayOriginKind(options.endpoint.cellUrl, options.endpoint.directorUrl);
    const handshakeArgs: PairedE2EEV2ClientHandshakeArgs = {
      primitives: HARMONY_PAIRED_E2EE_PRIMITIVES,
      hostPublicKeyB64: options.desktopPublicKeyB64,
      transport: 'relay',
      relayHostId: options.endpoint.relayHostId,
      v2TokenCapabilities: options.v2TokenCapabilities === true
    };
    if (options.clientKeyPair !== undefined) {
      handshakeArgs.clientKeyPair = options.clientKeyPair;
    }
    if (options.clientNonce !== undefined) {
      handshakeArgs.clientNonce = options.clientNonce;
    }
    this.handshake = createPairedE2EEV2ClientHandshake(handshakeArgs);
    const url = relayConnectWebSocketUrl(options.endpoint.cellUrl, options.endpoint.relayHostId);
    const headers: Record<string, string> = {
      'authorization': encodeRelayPhoneAuthHeader(options.credential),
      'x-orca-e2ee-hello': toBase64Url(encodeBase64(encodeUtf8(this.handshake.helloText())))
    };
    const events: RelaySocketEvents = {
      onOpen: (): void => this.handleOpen(),
      onMessage: (data: string | ArrayBuffer): void => this.handleMessage(data),
      onClose: (code: number, reason: string): void => this.handleClose(code, reason),
      onError: (error: Error): void => this.handleTransportError(error)
    };
    const factory: RelayLinkSocketFactory = options.createSocket !== undefined
      ? options.createSocket
      : createHarmonyRelaySocket;
    this.socket = factory(url, headers, events);
    const channelArgs: PairedE2EEV2PhysicalChannelArgs = {
      handshake: this.handshake,
      socket: this.socket,
      credential: { kind: 'token', deviceToken: options.deviceToken },
      decodeBinary: (raw: ArrayBuffer): Uint8Array | null => new Uint8Array(raw),
      inflateFrame: (frame: Uint8Array): PairedE2EEV2InflatedFrame | null => inflateCompressedFrame(frame),
      onAuthenticated: (): void => this.handleAuthenticated(),
      onText: (plaintext: string): void => {
        if (this.options.onText !== undefined) {
          this.options.onText(plaintext);
        }
      },
      onBinary: (payload: Uint8Array): void => {
        if (this.options.onBinary !== undefined) {
          this.options.onBinary(payload);
        }
      },
      onError: (error: Error): void => this.fail(error)
    };
    if (options.clientCapabilities !== undefined) {
      channelArgs.clientCapabilities = options.clientCapabilities;
    } else if (options.v2TokenCapabilities === true) {
      channelArgs.clientCapabilities = [COMPRESSED_FRAMES_CLIENT_CAPABILITY];
    }
    if (options.onReadyAccepted !== undefined) {
      channelArgs.onReadyAccepted = options.onReadyAccepted;
    }
    this.channel = new PairedE2EEV2PhysicalChannel(channelArgs);
  }

  /** 建立 WebSocket 并完成 relay-hello 与 E2EE 认证；认证成功后 resolve。 */
  connect(): Promise<void> {
    if (this.connectStarted) {
      return Promise.reject(new Error('Relay E2EE connection already started'));
    }
    if (this.closed) {
      return Promise.reject(new Error('Relay E2EE connection closed'));
    }
    this.connectStarted = true;
    return new Promise<void>((resolve, reject) => {
      this.connectResolve = resolve;
      this.connectReject = reject;
      const timeoutMs = this.options.connectTimeoutMs !== undefined
        ? this.options.connectTimeoutMs
        : DEFAULT_CONNECT_TIMEOUT_MS;
      this.connectTimer = setTimeout(() => {
        this.fail(new Error('Relay connection timeout'));
      }, timeoutMs);
      try {
        this.socket.connect().catch((error: Object) => {
          this.fail(asError(error));
        });
      } catch (error) {
        this.fail(asError(error));
      }
    });
  }

  isAuthenticated(): boolean {
    return this.authenticated;
  }

  sendText(plaintext: string): boolean {
    return !this.closed && this.channel.sendText(plaintext);
  }

  /** 与认证帧同批流水发送：认证帧已发出、等待回执期间也允许。 */
  sendEarlyText(plaintext: string): boolean {
    return !this.closed && this.channel.sendEarlyText(plaintext);
  }

  sendBinary(plaintext: Uint8Array): boolean {
    return !this.closed && this.channel.sendBinary(plaintext);
  }

  /** 已交给 socket 但未落定，加上物理信道暂存的字节数。 */
  backlogBytes(): number {
    return this.socket.bufferedAmount + this.channel.queuedBytes();
  }

  getTranscriptHashB64(): string | null {
    return this.channel.getTranscriptHashB64();
  }

  getOriginKind(): RelayOriginKind {
    return this.originKind;
  }

  /** 主动关闭：不回调 onError。 */
  close(): void {
    if (this.closed) {
      return;
    }
    this.closed = true;
    this.clearTimers();
    this.channel.dispose();
    try {
      this.socket.close();
    } catch (error) {
      // 关闭失败无需再上报。
    }
    this.failConnect(new Error('Relay connection closed'));
  }

  private handleOpen(): void {
    if (this.closed) {
      return;
    }
    if (!this.outerReady) {
      const auth: RelayAuthFrame = {
        type: 'relay-auth',
        v: 1,
        mode: 'connect',
        credential: this.options.credential
      };
      try {
        this.socket.send(JSON.stringify(auth));
      } catch (error) {
        this.fail(asError(error));
        return;
      }
    }
    if (this.options.onOpen !== undefined) {
      this.options.onOpen();
    }
  }

  private handleMessage(raw: string | ArrayBuffer): void {
    if (this.closed || this.rejectedHelloCode !== null) {
      return;
    }
    if (this.outerReady) {
      this.channel.handleMessage(raw);
      return;
    }
    try {
      this.acceptHello(raw);
    } catch (error) {
      this.fail(asError(error));
    }
  }

  private acceptHello(raw: string | ArrayBuffer): void {
    if (typeof raw !== 'string') {
      throw new Error('Expected plaintext relay hello');
    }
    const hello = parseRelayPhoneHelloText(raw as string);
    if (hello === null) {
      throw new Error('Invalid relay hello');
    }
    if (!hello.ok) {
      if (hello.code === undefined) {
        throw new Error('Invalid relay hello');
      }
      // 不改用通用错误：等 close 到来，保留恢复逻辑需要的类型化关闭码。
      this.rejectedHelloCode = hello.code;
      this.awaitClose();
      return;
    }
    if (hello.credentialKind !== this.options.expectedCredentialKind) {
      throw new Error('Relay credential resolved as an unexpected credential kind');
    }
    this.outerReady = true;
    if (this.options.onHello !== undefined) {
      const accepted = this.options.onHello(hello);
      if (!accepted) {
        this.fail(new Error('Relay hello rejected by client'));
        return;
      }
    }
    if (!this.closed && hello.e2eeHelloForwarded !== true) {
      this.channel.start();
    }
  }

  private handleAuthenticated(): void {
    this.authenticated = true;
    this.clearConnectTimer();
    const resolve = this.connectResolve;
    this.connectResolve = null;
    this.connectReject = null;
    if (resolve !== null) {
      resolve();
    }
    if (this.options.onAuthenticated !== undefined) {
      this.options.onAuthenticated();
    }
  }

  private handleTransportError(error: Error): void {
    if (this.closed) {
      return;
    }
    // error 常先于 close 到达；等 close 以保留类型化的中继关闭码与原因。
    this.awaitClose();
  }

  private handleClose(code: number, reason: string): void {
    this.clearCloseGrace();
    if (this.closed) {
      return;
    }
    const hostReason = relayHostCloseReasonFrom(reason);
    if (hostReason !== null && this.options.onHostCloseReason !== undefined) {
      this.options.onHostCloseReason(hostReason);
    }
    const outerCode = this.rejectedHelloCode !== null
      ? this.rejectedHelloCode
      : (code !== 0 ? code : 1006);
    const closeError = asError(new RelayOuterError(
      outerCode,
      this.rejectedHelloCode !== null,
      reason,
      this.originKind
    ));
    this.fail(closeError);
  }

  private awaitClose(): void {
    if (this.closeGraceTimer !== null || this.closed) {
      return;
    }
    this.closeGraceTimer = setTimeout(() => {
      this.closeGraceTimer = null;
      const code = this.rejectedHelloCode !== null ? this.rejectedHelloCode : 1006;
      const graceError = asError(new RelayOuterError(
        code,
        this.rejectedHelloCode !== null,
        '',
        this.originKind
      ));
      this.fail(graceError);
    }, RELAY_ERROR_CLOSE_GRACE_MS);
  }

  private fail(error: Error): void {
    if (this.closed) {
      return;
    }
    this.closed = true;
    this.clearTimers();
    this.channel.dispose();
    try {
      this.socket.close();
    } catch (closeError) {
      // socket 可能已关闭。
    }
    this.failConnect(error);
    if (this.options.onError !== undefined) {
      this.options.onError(error);
    }
  }

  private failConnect(error: Error): void {
    const reject = this.connectReject;
    this.connectResolve = null;
    this.connectReject = null;
    if (reject !== null) {
      reject(error);
    }
  }

  private clearTimers(): void {
    this.clearConnectTimer();
    this.clearCloseGrace();
  }

  private clearConnectTimer(): void {
    if (this.connectTimer !== null) {
      clearTimeout(this.connectTimer);
      this.connectTimer = null;
    }
  }

  private clearCloseGrace(): void {
    if (this.closeGraceTimer !== null) {
      clearTimeout(this.closeGraceTimer);
      this.closeGraceTimer = null;
    }
  }
}

function asError(error: Object | null): Error {
  if (error instanceof Error) {
    return error;
  }
  return new Error(String(error));
}
