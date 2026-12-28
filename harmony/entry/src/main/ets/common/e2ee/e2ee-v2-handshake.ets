import { MobileE2EETransport } from './e2ee-v2-contract';
import { MobileE2EEV2Cipher } from './e2ee-v2-framing';
import { PairedE2EEKeyPair } from './e2ee-x25519';
import {
  PairedE2EEV2ClientSession,
  PairedE2EEV2ReadyResult
} from './e2ee-v2-client-session';
import { PairedE2EEPrimitives } from './paired-e2ee-primitives';

/**
 * E2EE v2 客户端握手（client handshake）：负责 hello、ready 判定、token 认证与认证回执分类。
 * 对应主机端 paired-e2ee-client-handshake.ts 的 v2 分支；鸿蒙端只支持 v2 + aes-256-gcm + token 凭据，
 * 不提供 legacy NaCl 与 device-key 签名凭据。
 */

export interface PairedE2EEV2Channel {
  sealText: (plaintext: string) => string;
  openText: (frame: string) => string | null;
  sealBinary: (plaintext: Uint8Array) => Uint8Array;
  openBinary: (frame: Uint8Array) => Uint8Array | null;
}

export interface PairedE2EEV2TokenCredential {
  kind: 'token';
  deviceToken: string;
}

export interface PairedE2EEV2SealAuthOptions {
  clientCapabilities?: string[];
}

export interface PairedE2EEV2AuthReply {
  kind: 'authenticated' | 'rejected' | 'invalid';
  type?: string | null;
  errorCode?: string | null;
  errorDeviceId?: string;
}

export interface PairedE2EEV2ClientHandshakeArgs {
  primitives: PairedE2EEPrimitives;
  hostPublicKeyB64: string;
  transport: MobileE2EETransport;
  relayHostId?: string;
  ciphers?: MobileE2EEV2Cipher[];
  clientKeyPair?: PairedE2EEKeyPair;
  clientNonce?: Uint8Array;
  // 与主机端 v2TokenCapabilities 对齐：为 true 时 sealAuth 才在 token 认证里附带 clientCapabilities。
  v2TokenCapabilities?: boolean;
}

export interface PairedE2EEV2ClientHandshake {
  readonly framing: 'v2';
  readonly channel: PairedE2EEV2Channel;
  helloText: () => string;
  precomputeSharedSecret: () => void;
  acceptReadyText: (frame: string) => PairedE2EEV2ReadyResult;
  transcriptHashB64: () => string | null;
  sealAuth: (
    credential: PairedE2EEV2TokenCredential,
    options?: PairedE2EEV2SealAuthOptions
  ) => string;
  classifyAuthReply: (plaintext: string) => PairedE2EEV2AuthReply;
}

interface PairedE2EEV2TokenAuthMessage {
  type: 'e2ee_auth';
  v: 2;
  transcriptHashB64: string;
  deviceToken: string;
  clientCapabilities?: string[];
}

type JsonMap = Record<string, Object | null>;

class SessionChannel implements PairedE2EEV2Channel {
  private readonly session: PairedE2EEV2ClientSession;

  constructor(session: PairedE2EEV2ClientSession) {
    this.session = session;
  }

  sealText(plaintext: string): string {
    return this.session.sealText(plaintext);
  }

  openText(frame: string): string | null {
    return this.session.openText(frame);
  }

  sealBinary(plaintext: Uint8Array): Uint8Array {
    return this.session.sealBinary(plaintext);
  }

  openBinary(frame: Uint8Array): Uint8Array | null {
    return this.session.openBinary(frame);
  }
}

class PairedE2EEV2ClientHandshakeImpl implements PairedE2EEV2ClientHandshake {
  readonly framing: 'v2' = 'v2';
  readonly channel: PairedE2EEV2Channel;
  private readonly args: PairedE2EEV2ClientHandshakeArgs;
  private readonly session: PairedE2EEV2ClientSession;

  constructor(args: PairedE2EEV2ClientHandshakeArgs) {
    this.args = args;
    this.session = PairedE2EEV2ClientSession.create({
      primitives: args.primitives,
      desktopPublicKeyB64: args.hostPublicKeyB64,
      transport: args.transport,
      relayHostId: args.relayHostId,
      ciphers: args.ciphers,
      clientKeyPair: args.clientKeyPair,
      clientNonce: args.clientNonce
    });
    this.channel = new SessionChannel(this.session);
  }

  helloText(): string {
    return JSON.stringify(this.session.hello);
  }

  precomputeSharedSecret(): void {
    this.session.precomputeSharedSecret();
  }

  acceptReadyText(frame: string): PairedE2EEV2ReadyResult {
    return this.session.classifyReadyText(frame);
  }

  transcriptHashB64(): string | null {
    return this.session.isReady ? this.session.transcriptHashB64 : null;
  }

  sealAuth(
    credential: PairedE2EEV2TokenCredential,
    options?: PairedE2EEV2SealAuthOptions
  ): string {
    if (credential.kind !== 'token') {
      throw new Error('E2EE v2 Harmony handshake only supports token credentials');
    }
    const message: PairedE2EEV2TokenAuthMessage = {
      type: 'e2ee_auth',
      v: 2,
      transcriptHashB64: this.session.transcriptHashB64,
      deviceToken: credential.deviceToken
    };
    if (this.args.v2TokenCapabilities && options?.clientCapabilities !== undefined) {
      message.clientCapabilities = options.clientCapabilities;
    }
    return this.session.sealText(JSON.stringify(message));
  }

  classifyAuthReply(plaintext: string): PairedE2EEV2AuthReply {
    let parsed: Object | null = null;
    try {
      parsed = JSON.parse(plaintext) as Object | null;
    } catch (error) {
      return invalidReply();
    }
    return classifyPairedE2EEV2AuthReply(parsed, this.session.transcriptHashB64);
  }
}

export function createPairedE2EEV2ClientHandshake(
  args: PairedE2EEV2ClientHandshakeArgs
): PairedE2EEV2ClientHandshake {
  return new PairedE2EEV2ClientHandshakeImpl(args);
}

/** 认证回执必须精确回显本会话 transcript 哈希与 v2 版本，多字段或版本不符都归为 rejected。 */
export function classifyPairedE2EEV2AuthReply(
  reply: Object | null,
  transcriptHashB64: string
): PairedE2EEV2AuthReply {
  const map = asJsonMap(reply);
  if (
    map !== null &&
    Object.keys(map).length === 3 &&
    readString(map, 'type') === 'e2ee_authenticated' &&
    readNumber(map, 'v') === 2 &&
    readString(map, 'transcriptHashB64') === transcriptHashB64
  ) {
    const authenticated: PairedE2EEV2AuthReply = { kind: 'authenticated' };
    return authenticated;
  }
  return rejectedReply(map);
}

function invalidReply(): PairedE2EEV2AuthReply {
  const reply: PairedE2EEV2AuthReply = { kind: 'invalid' };
  return reply;
}

function rejectedReply(map: JsonMap | null): PairedE2EEV2AuthReply {
  if (map === null) {
    const reply: PairedE2EEV2AuthReply = {
      kind: 'rejected',
      type: null,
      errorCode: null
    };
    return reply;
  }
  const errorMap = asJsonMap(readMember(map, 'error'));
  const errorDeviceId = readString(errorMap, 'deviceId');
  const reply: PairedE2EEV2AuthReply = {
    kind: 'rejected',
    type: readString(map, 'type'),
    errorCode: readString(errorMap, 'code')
  };
  if (errorDeviceId !== null) {
    reply.errorDeviceId = errorDeviceId;
  }
  return reply;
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

function readMember(map: JsonMap | null, key: string): Object | null | undefined {
  if (map === null) {
    return undefined;
  }
  const value: Object | null | undefined = map[key];
  return value;
}

function readString(map: JsonMap | null, key: string): string | null {
  const value = readMember(map, key);
  if (typeof value !== 'string') {
    return null;
  }
  return value as string;
}

function readNumber(map: JsonMap | null, key: string): number | null {
  const value = readMember(map, key);
  if (typeof value !== 'number') {
    return null;
  }
  return value as number;
}
