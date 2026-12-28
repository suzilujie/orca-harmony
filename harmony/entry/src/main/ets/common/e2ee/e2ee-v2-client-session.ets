import { equalBytes } from './e2ee-bytes';
import { encodeUtf8 } from './e2ee-codec';
import {
  encodeMobileE2EEV2Transcript,
  MOBILE_E2EE_V2_PROTOCOL,
  MobileE2EEV2Capabilities,
  MobileE2EEV2Context,
  MobileE2EEV2Hello,
  MobileE2EETransport,
  validateMobileE2EEV2Handshake
} from './e2ee-v2-contract';
import {
  MobileE2EEPayloadKind,
  MobileE2EEV2Cipher,
  MobileE2EEV2OpenArgs,
  MobileE2EEV2SealArgs,
  openMobileE2EEV2Frame,
  sealMobileE2EEV2Frame,
  supportedMobileE2EEV2Ciphers
} from './e2ee-v2-framing';
import { PairedE2EEV2KeySchedule, PairedE2EEV2KeyScheduleArgs } from './e2ee-hkdf';
import { PairedE2EEKeyPair } from './e2ee-x25519';
import { PairedE2EEPrimitives } from './paired-e2ee-primitives';

/**
 * E2EE v2 客户端会话（client session）：生成 hello、校验 ready、派生会话密钥并封解加密帧。
 * 与主机端 paired-e2ee-v2-client-session.ts 对齐；差异：
 * - 鸿蒙加密框架无 XSalsa20-Poly1305，hello 始终携带 ciphers 且只提供 aes-256-gcm；
 * - acceptReadyText/classifyReadyText 直接接受网络文本帧，解析失败返回 invalid。
 */

export type PairedE2EEV2ReadyResult = 'accepted' | 'host_key_mismatch' | 'invalid' | 'unexpected';

export interface PairedE2EEV2ClientSessionArgs {
  primitives: PairedE2EEPrimitives;
  desktopPublicKeyB64: string;
  transport: MobileE2EETransport;
  relayHostId?: string;
  clientNonce?: Uint8Array;
  clientKeyPair?: PairedE2EEKeyPair;
  ciphers?: MobileE2EEV2Cipher[];
}

const CLIENT_NONCE_LENGTH = 32;
const SUPPORTED_SESSION_CIPHER: MobileE2EEV2Cipher = 'aes-256-gcm';

export class PairedE2EEV2ClientSession {
  readonly hello: MobileE2EEV2Hello;
  private readonly primitives: PairedE2EEPrimitives;
  private readonly clientSecretKey: Uint8Array;
  private readonly pinnedDesktopPublicKey: Uint8Array;
  private inboundCounter: bigint = 0n;
  private outboundCounter: bigint = 0n;
  private schedule: PairedE2EEV2KeySchedule | null = null;
  private precomputedSharedSecret: Uint8Array | null = null;
  private cipher: MobileE2EEV2Cipher = SUPPORTED_SESSION_CIPHER;
  private transcriptHashB64Value: string | null = null;

  private constructor(
    primitives: PairedE2EEPrimitives,
    clientSecretKey: Uint8Array,
    pinnedDesktopPublicKey: Uint8Array,
    hello: MobileE2EEV2Hello
  ) {
    this.primitives = primitives;
    this.clientSecretKey = clientSecretKey;
    this.pinnedDesktopPublicKey = pinnedDesktopPublicKey;
    this.hello = hello;
  }

  static create(args: PairedE2EEV2ClientSessionArgs): PairedE2EEV2ClientSession {
    const primitives = args.primitives;
    const keyPair = args.clientKeyPair !== undefined ? args.clientKeyPair : primitives.generateKeyPair();
    const clientNonce = args.clientNonce !== undefined ? args.clientNonce : primitives.randomBytes(CLIENT_NONCE_LENGTH);
    if (clientNonce.length !== CLIENT_NONCE_LENGTH) {
      throw new Error(`Invalid client nonce length: ${clientNonce.length}`);
    }
    const offeredCiphers = resolveOfferedCiphers(args.ciphers);
    const capabilities: MobileE2EEV2Capabilities = {
      framing: [2],
      payloadKinds: ['text', 'binary'],
      ciphers: offeredCiphers
    };
    const context: MobileE2EEV2Context = {
      protocol: MOBILE_E2EE_V2_PROTOCOL,
      initiator: 'mobile',
      responder: 'desktop',
      transport: args.transport
    };
    if (args.relayHostId) {
      context.relayHostId = args.relayHostId;
    }
    const hello: MobileE2EEV2Hello = {
      type: 'e2ee_hello',
      v: 2,
      clientPublicKeyB64: primitives.publicKeyToBase64(keyPair.publicKey),
      clientNonceB64: primitives.encodeBase64(clientNonce),
      capabilities: capabilities,
      context: context
    };
    return new PairedE2EEV2ClientSession(
      primitives,
      keyPair.secretKey,
      primitives.publicKeyFromBase64(args.desktopPublicKeyB64),
      hello
    );
  }

  /** 在等待连接/中继期间预计算 X25519 共享密钥，acceptReady 时只做 HKDF。 */
  precomputeSharedSecret(): void {
    if (this.precomputedSharedSecret === null) {
      this.precomputedSharedSecret = this.primitives.deriveSharedKey(
        this.clientSecretKey,
        this.pinnedDesktopPublicKey
      );
    }
  }

  classifyReady(ready: Object | null): PairedE2EEV2ReadyResult {
    const handshake = validateMobileE2EEV2Handshake(this.hello, ready);
    if (handshake === null) {
      return 'unexpected';
    }
    if (!equalBytes(handshake.desktopPublicKey, this.pinnedDesktopPublicKey)) {
      return 'host_key_mismatch';
    }
    const selectedCipher = handshake.ready.selection.cipher;
    if (selectedCipher === undefined || selectedCipher !== SUPPORTED_SESSION_CIPHER) {
      return 'unexpected';
    }
    this.cipher = SUPPORTED_SESSION_CIPHER;
    const sharedSecret = this.precomputedSharedSecret !== null
      ? this.precomputedSharedSecret
      : this.primitives.deriveSharedKey(this.clientSecretKey, this.pinnedDesktopPublicKey);
    this.precomputedSharedSecret = null;
    const scheduleArgs: PairedE2EEV2KeyScheduleArgs = {
      sharedSecret: sharedSecret,
      transcript: encodeMobileE2EEV2Transcript(handshake),
      clientNonce: handshake.clientNonce,
      desktopNonce: handshake.desktopNonce
    };
    const schedule = this.primitives.deriveV2KeySchedule(scheduleArgs);
    this.schedule = schedule;
    this.transcriptHashB64Value = this.primitives.encodeBase64(schedule.transcriptHash);
    return 'accepted';
  }

  /** 解析明文文本帧（e2ee_ready JSON）；非 JSON 返回 invalid，JSON 但形状不符返回 unexpected。 */
  classifyReadyText(readyText: string): PairedE2EEV2ReadyResult {
    let parsed: Object | null = null;
    try {
      parsed = JSON.parse(readyText) as Object | null;
    } catch (error) {
      return 'invalid';
    }
    return this.classifyReady(parsed);
  }

  acceptReady(ready: Object | null): boolean {
    return this.classifyReady(ready) === 'accepted';
  }

  acceptReadyText(readyText: string): boolean {
    return this.classifyReadyText(readyText) === 'accepted';
  }

  get isReady(): boolean {
    return this.transcriptHashB64Value !== null;
  }

  get transcriptHashB64(): string {
    if (this.transcriptHashB64Value === null) {
      throw new Error('E2EE v2 ready has not been accepted');
    }
    return this.transcriptHashB64Value;
  }

  openText(frameB64: string): string | null {
    const frame = this.primitives.decodeCanonicalBase64(frameB64);
    if (frame === null) {
      return null;
    }
    const plaintext = this.open(frame, 'text');
    if (plaintext === null) {
      return null;
    }
    return this.primitives.decodeUtf8(plaintext);
  }

  openBinary(frame: Uint8Array): Uint8Array | null {
    return this.open(frame, 'binary');
  }

  sealText(plaintext: string): string {
    return this.primitives.encodeBase64(this.seal(encodeUtf8(plaintext), 'text'));
  }

  sealBinary(plaintext: Uint8Array): Uint8Array {
    return this.seal(plaintext, 'binary');
  }

  private open(frame: Uint8Array, payloadKind: MobileE2EEPayloadKind): Uint8Array | null {
    const schedule = this.schedule;
    if (schedule === null) {
      return null;
    }
    const args: MobileE2EEV2OpenArgs = {
      frame: frame,
      key: schedule.desktopToMobileKey,
      sessionId: schedule.sessionId,
      direction: 'desktop-to-mobile',
      payloadKind: payloadKind,
      expectedCounter: this.inboundCounter,
      cipher: this.cipher
    };
    const plaintext = openMobileE2EEV2Frame(args);
    if (plaintext !== null) {
      this.inboundCounter += 1n;
    }
    return plaintext;
  }

  private seal(plaintext: Uint8Array, payloadKind: MobileE2EEPayloadKind): Uint8Array {
    const schedule = this.schedule;
    if (schedule === null) {
      throw new Error('E2EE v2 ready has not been accepted');
    }
    const args: MobileE2EEV2SealArgs = {
      payload: plaintext,
      key: schedule.mobileToDesktopKey,
      sessionId: schedule.sessionId,
      direction: 'mobile-to-desktop',
      payloadKind: payloadKind,
      counter: this.outboundCounter,
      cipher: this.cipher
    };
    const frame = sealMobileE2EEV2Frame(args);
    this.outboundCounter += 1n;
    return frame;
  }
}

/** 过滤出鸿蒙端真正支持的 cipher；未指定时默认只提供 aes-256-gcm，避免主机按默认选 XSalsa20。 */
function resolveOfferedCiphers(requested: MobileE2EEV2Cipher[] | undefined): MobileE2EEV2Cipher[] {
  const candidates = requested !== undefined && requested.length > 0
    ? requested
    : supportedMobileE2EEV2Ciphers();
  const offered: MobileE2EEV2Cipher[] = [];
  for (let i = 0; i < candidates.length; i++) {
    const cipher = candidates[i];
    if (cipher === 'aes-256-gcm' && !containsCipher(offered, cipher)) {
      offered.push(cipher);
    }
  }
  if (offered.length === 0) {
    throw new Error('No supported E2EE v2 cipher: HarmonyOS requires aes-256-gcm');
  }
  return offered;
}

function containsCipher(ciphers: MobileE2EEV2Cipher[], target: MobileE2EEV2Cipher): boolean {
  for (let i = 0; i < ciphers.length; i++) {
    if (ciphers[i] === target) {
      return true;
    }
  }
  return false;
}
