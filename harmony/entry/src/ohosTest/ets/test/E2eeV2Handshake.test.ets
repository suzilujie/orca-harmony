import { describe, it, expect } from '@ohos/hypium';
import { decodeBase64, encodeBase64 } from '../../../main/ets/common/e2ee/e2ee-codec';
import { PairedE2EEKeyPair } from '../../../main/ets/common/e2ee/e2ee-x25519';
import { HARMONY_PAIRED_E2EE_PRIMITIVES } from '../../../main/ets/common/e2ee/paired-e2ee-primitives';
import {
  createPairedE2EEV2ClientHandshake,
  PairedE2EEV2AuthReply,
  PairedE2EEV2ClientHandshake
} from '../../../main/ets/common/e2ee/e2ee-v2-handshake';
import {
  PairedE2EEAuthenticationError,
  PairedE2EEHostKeyMismatchError,
  PairedE2EEV2InflatedFrame,
  PairedE2EEV2PhysicalChannel,
  PairedE2EEV2Socket
} from '../../../main/ets/common/e2ee/e2ee-v2-physical-channel';

// 向量来源：与 E2eeV2ClientSession.test.ets 同一组 Alice/Bob 直连会话；认证帧与主机回执由本仓库 Node 端 aes-256-gcm 算法生成。
const SESSION_HELLO_JSON = '{"type":"e2ee_hello","v":2,"clientPublicKeyB64":"hSDwCYkwp1R0i33ctD73Wg2/Og0mOBr066SpjqqbTmo=","clientNonceB64":"AgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgI=","capabilities":{"framing":[2],"payloadKinds":["text","binary"],"ciphers":["aes-256-gcm"]},"context":{"protocol":"orca-mobile-e2ee","initiator":"mobile","responder":"desktop","transport":"direct"}}';
const SESSION_READY_JSON = '{"type":"e2ee_ready","v":2,"desktopPublicKeyB64":"3p7bfXt9wbTTW2HC7OQ1Nz+DQ8hbeGdNrfx+FG+IK08=","clientNonceB64":"AgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgI=","desktopNonceB64":"BAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQ=","selection":{"framing":2,"payloadKinds":["text","binary"],"cipher":"aes-256-gcm"},"context":{"protocol":"orca-mobile-e2ee","initiator":"mobile","responder":"desktop","transport":"direct"}}';

const ALICE_PRIVATE_HEX = '77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a';
const ALICE_PUBLIC_HEX = '8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a';
const BOB_PUBLIC_B64 = '3p7bfXt9wbTTW2HC7OQ1Nz+DQ8hbeGdNrfx+FG+IK08=';

const SESSION_TRANSCRIPT_HASH_B64 = 'f1IggEcE9a9rq/snrHaNTh4KvXZVYh4qfgj+8tvGBkM=';
const HOST_TEXT0_B64 = 'bp8CAgAAAAAAAAAA3k3wbL2ld9G0o0Kr8cBHIGFI9/2ai+sZsH+8Ag==';
const HOST_BIN1_B64 = 'bp8CAwAAAAAAAAABnwQuTUBxtMI4CyXFk07wlRKkf13WOPw=';
const HOST_BIN1_PAYLOAD_HEX = '000102fffe0a0d';
const MOBILE_TEXT0_B64 = 'bp8CAAAAAAAAAAAArUpJH3WLIoqPt1vGm8tWRxjdC8i7fRJakNA=';
const MOBILE_BIN1_B64 = 'bp8CAQAAAAAAAAABea/5hUjhdf4CqUw3SUMGzjbWKctb';
const MOBILE_BIN1_PAYLOAD_HEX = '09080700ff';
const AUTH_FRAME_B64 = 'bp8CAAAAAAAAAAAA2RpCmo0m7ydS9qsX662+yBeQUtWua1sU3cUIIdZ2UwoEjUrnzmn1BDS9kjmrqBFj4ptVNLd3oP11zlIJKiUIMYFyS1X1oDevlxHTkxXPPqeqzjSo4cNNHL65ESHhFEYEfcisvAQcASbqgnXd4E3ivttmnKFIIU9skUDTu/jPCWa5Yas=';
const MOBILE_TEXT1_B64 = 'bp8CAAAAAAAAAAAB3ZpH2tAnh91h7N/FjDThyL8Hpb9RtHfQipM=';
const HOST_AUTH_ACK_B64 = 'bp8CAgAAAAAAAAAA1+W7E+ifRauOLSU14w/CenwY7OnHiqxQ+W7hF5iBclCVo2cKDDAogt8/RX7KcL0/gYHSDkNgwt8OchDDw3mMiYD53E3tuWvNrT7v7yWP5i5mtfpLpujUz9E4JfC1lSslv9/RgTR2MkpBfu86O+tA47rV+rnK7A==';
const HOST_TEXT1_B64 = 'bp8CAgAAAAAAAAABVAugkHK0ixoiWS3FykCWZQ2bVCtxMpAqkHuNUXlXF8xGvInr';
const HOST_ERROR_REJECT_B64 = 'bp8CAgAAAAAAAAAAybIAOmZSyz0U06dPZHxHsHwY7OnHiqxQ+W7hF5iBdleTpHBGVHsukdk1U37cKel+1NebDg0w1t8cZBbC3H+tkpb1vFf79jScuG7B7WDwpxk6oqxSsqOFjYEUIciInnonraWx9Ql7cBYWO/hs';

function repeatByte(byte: number, length: number): Uint8Array {
  const out = new Uint8Array(length);
  out.fill(byte);
  return out;
}

function hexToBytes(hex: string): Uint8Array {
  const out = new Uint8Array(hex.length / 2);
  for (let i = 0; i < out.length; i++) {
    out[i] = parseInt(hex.substring(i * 2, i * 2 + 2), 16);
  }
  return out;
}

function bytesToHex(bytes: Uint8Array): string {
  let text = '';
  for (let i = 0; i < bytes.length; i++) {
    const value = bytes[i];
    text += '0123456789abcdef'.charAt((value >> 4) & 0x0f);
    text += '0123456789abcdef'.charAt(value & 0x0f);
  }
  return text;
}

function bytesToArrayBuffer(bytes: Uint8Array): ArrayBuffer {
  const copy = new Uint8Array(bytes.length);
  copy.set(bytes);
  return copy.buffer;
}

function throwsError(action: () => void): boolean {
  try {
    action();
    return false;
  } catch (error) {
    return true;
  }
}

function createHandshake(hostKeyB64: string = BOB_PUBLIC_B64): PairedE2EEV2ClientHandshake {
  const keyPair: PairedE2EEKeyPair = {
    publicKey: hexToBytes(ALICE_PUBLIC_HEX),
    secretKey: hexToBytes(ALICE_PRIVATE_HEX)
  };
  return createPairedE2EEV2ClientHandshake({
    primitives: HARMONY_PAIRED_E2EE_PRIMITIVES,
    hostPublicKeyB64: hostKeyB64,
    transport: 'direct',
    clientNonce: repeatByte(2, 32),
    clientKeyPair: keyPair
  });
}

class FakeSocket implements PairedE2EEV2Socket {
  readonly OPEN: number = 1;
  readyState: number = 1;
  bufferedAmount: number = 0;
  readonly sent: string[] = [];
  readonly sentBinary: Uint8Array[] = [];

  send(frame: string | Uint8Array): void {
    if (typeof frame === 'string') {
      this.sent.push(frame);
    } else {
      this.sentBinary.push(frame as Uint8Array);
    }
  }
}

interface ChannelHarness {
  channel: PairedE2EEV2PhysicalChannel;
  socket: FakeSocket;
  texts: string[];
  binaries: Uint8Array[];
  errors: Error[];
  readyAccepted: boolean[];
  authenticated: boolean[];
}

function createHarness(hostKeyB64: string = BOB_PUBLIC_B64): ChannelHarness {
  const socket = new FakeSocket();
  const texts: string[] = [];
  const binaries: Uint8Array[] = [];
  const errors: Error[] = [];
  const readyAccepted: boolean[] = [false];
  const authenticated: boolean[] = [false];
  const handshake = createHandshake(hostKeyB64);
  const channel = new PairedE2EEV2PhysicalChannel({
    handshake: handshake,
    socket: socket,
    credential: { kind: 'token', deviceToken: 'token' },
    decodeBinary: (raw: ArrayBuffer): Uint8Array | null => new Uint8Array(raw),
    inflateFrame: (frame: Uint8Array): PairedE2EEV2InflatedFrame | null => null,
    onReadyAccepted: () => {
      readyAccepted[0] = true;
    },
    onAuthenticated: () => {
      authenticated[0] = true;
    },
    onText: (plaintext: string) => {
      texts.push(plaintext);
    },
    onBinary: (plaintext: Uint8Array) => {
      binaries.push(plaintext);
    },
    onError: (error: Error) => {
      errors.push(error);
    }
  });
  return {
    channel: channel,
    socket: socket,
    texts: texts,
    binaries: binaries,
    errors: errors,
    readyAccepted: readyAccepted,
    authenticated: authenticated
  };
}

export default function e2eeV2HandshakeTest() {
  describe('E2eeV2Handshake', () => {
    it('handshake_hello_ready_and_channel_match_node_vector', 0, () => {
      const handshake = createHandshake();
      expect(handshake.framing).assertEqual('v2');
      expect(handshake.helloText()).assertEqual(SESSION_HELLO_JSON);
      expect(handshake.transcriptHashB64() === null).assertTrue();
      expect(throwsError(() => {
        handshake.sealAuth({ kind: 'token', deviceToken: 'token' });
      })).assertTrue();

      expect(handshake.acceptReadyText('not-json{')).assertEqual('invalid');
      expect(handshake.acceptReadyText('{}')).assertEqual('unexpected');
      expect(handshake.acceptReadyText(SESSION_READY_JSON)).assertEqual('accepted');
      expect(handshake.transcriptHashB64()).assertEqual(SESSION_TRANSCRIPT_HASH_B64);

      expect(handshake.channel.openText(HOST_TEXT0_B64)).assertEqual('from-desktop');
      expect(handshake.channel.sealText('to-desktop')).assertEqual(MOBILE_TEXT0_B64);
    });

    it('handshake_token_auth_frame_matches_node_vector', 0, () => {
      const handshake = createHandshake();
      expect(handshake.acceptReadyText(SESSION_READY_JSON)).assertEqual('accepted');
      expect(handshake.sealAuth({ kind: 'token', deviceToken: 'token' })).assertEqual(AUTH_FRAME_B64);
      // 认证帧占用出站计数 0，后续文本帧从计数 1 开始。
      expect(handshake.channel.sealText('to-desktop')).assertEqual(MOBILE_TEXT1_B64);
    });

    it('handshake_classifies_auth_replies_and_host_key_mismatch', 0, () => {
      const handshake = createHandshake();
      expect(handshake.acceptReadyText(SESSION_READY_JSON)).assertEqual('accepted');

      const authenticated: PairedE2EEV2AuthReply = handshake.classifyAuthReply(
        '{"type":"e2ee_authenticated","v":2,"transcriptHashB64":"' + SESSION_TRANSCRIPT_HASH_B64 + '"}'
      );
      expect(authenticated.kind).assertEqual('authenticated');

      const rejected = handshake.classifyAuthReply(
        '{"type":"e2ee_error","error":{"code":"unauthorized","message":"revoked","deviceId":"dev-1"}}'
      );
      expect(rejected.kind).assertEqual('rejected');
      expect(rejected.type).assertEqual('e2ee_error');
      expect(rejected.errorCode).assertEqual('unauthorized');
      expect(rejected.errorDeviceId === 'dev-1').assertTrue();

      const wrongTranscript = handshake.classifyAuthReply(
        '{"type":"e2ee_authenticated","v":2,"transcriptHashB64":"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="}'
      );
      expect(wrongTranscript.kind).assertEqual('rejected');

      const extraField = handshake.classifyAuthReply(
        '{"type":"e2ee_authenticated","v":2,"transcriptHashB64":"' + SESSION_TRANSCRIPT_HASH_B64 + '","extra":1}'
      );
      expect(extraField.kind).assertEqual('rejected');
      expect(handshake.classifyAuthReply('not-json{').kind).assertEqual('invalid');
      expect(handshake.classifyAuthReply('"text"').kind).assertEqual('rejected');

      const otherKeyB64 = encodeBase64(repeatByte(9, 32));
      const mismatched = createHandshake(otherKeyB64);
      expect(mismatched.acceptReadyText(SESSION_READY_JSON)).assertEqual('host_key_mismatch');
      expect(mismatched.transcriptHashB64() === null).assertTrue();
    });

    it('physical_channel_runs_hello_ready_auth_then_sealed_frames', 0, () => {
      const h = createHarness();
      expect(h.channel.sendText('too-early')).assertFalse();
      h.channel.start();
      expect(h.socket.sent.length).assertEqual(1);
      expect(h.socket.sent[0]).assertEqual(SESSION_HELLO_JSON);

      h.channel.handleMessage(SESSION_READY_JSON);
      expect(h.socket.sent.length).assertEqual(2);
      expect(h.socket.sent[1]).assertEqual(AUTH_FRAME_B64);
      expect(h.readyAccepted[0]).assertTrue();
      expect(h.authenticated[0]).assertFalse();
      expect(h.channel.getTranscriptHashB64()).assertEqual(SESSION_TRANSCRIPT_HASH_B64);
      expect(h.channel.getAuthKind()).assertEqual('token');

      h.channel.handleMessage(HOST_AUTH_ACK_B64);
      expect(h.authenticated[0]).assertTrue();
      expect(h.errors.length).assertEqual(0);
      expect(h.channel.getState()).assertEqual('ready');

      h.channel.handleMessage(HOST_TEXT1_B64);
      expect(h.texts.length).assertEqual(1);
      expect(h.texts[0]).assertEqual('{"id":"1","ok":true}');
      expect(h.channel.sendText('to-desktop')).assertTrue();
      expect(h.socket.sent.length).assertEqual(3);
      expect(h.socket.sent[2]).assertEqual(MOBILE_TEXT1_B64);
    });

    it('physical_channel_pipelines_early_text_after_auth_frame', 0, () => {
      const h = createHarness();
      h.channel.start();
      h.channel.handleMessage(SESSION_READY_JSON);
      expect(h.channel.sendEarlyText('to-desktop')).assertTrue();
      expect(h.socket.sent.length).assertEqual(3);
      expect(h.socket.sent[2]).assertEqual(MOBILE_TEXT1_B64);
    });

    it('physical_channel_roundtrips_sealed_binary_frames', 0, () => {
      const h = createHarness();
      h.channel.start();
      h.channel.handleMessage(SESSION_READY_JSON);
      h.channel.handleMessage(HOST_AUTH_ACK_B64);
      h.channel.handleMessage(bytesToArrayBuffer(decodeBase64(HOST_BIN1_B64)));
      expect(h.binaries.length).assertEqual(1);
      expect(bytesToHex(h.binaries[0])).assertEqual(HOST_BIN1_PAYLOAD_HEX);

      expect(h.channel.sendBinary(hexToBytes(MOBILE_BIN1_PAYLOAD_HEX))).assertTrue();
      expect(h.socket.sentBinary.length).assertEqual(1);
      expect(encodeBase64(h.socket.sentBinary[0])).assertEqual(MOBILE_BIN1_B64);
    });

    it('physical_channel_fails_fast_on_auth_decrypt_and_rejection', 0, () => {
      const decryptFailure = createHarness();
      decryptFailure.channel.start();
      decryptFailure.channel.handleMessage(SESSION_READY_JSON);
      decryptFailure.channel.handleMessage('not-a-valid-frame');
      expect(decryptFailure.authenticated[0]).assertFalse();
      expect(decryptFailure.errors.length).assertEqual(1);
      expect(decryptFailure.errors[0].message).assertEqual('E2EE v2 authentication decryption failed');

      const rejected = createHarness();
      rejected.channel.start();
      rejected.channel.handleMessage(SESSION_READY_JSON);
      rejected.channel.handleMessage(HOST_ERROR_REJECT_B64);
      expect(rejected.authenticated[0]).assertFalse();
      expect(rejected.errors.length).assertEqual(1);
      expect(rejected.errors[0] instanceof PairedE2EEAuthenticationError).assertTrue();
      const authError = rejected.errors[0] as PairedE2EEAuthenticationError;
      expect(authError.code).assertEqual('unauthorized');
      expect(authError.deviceId).assertEqual('dev-1');
    });

    it('physical_channel_rejects_host_key_mismatch_before_sending_auth', 0, () => {
      const otherKeyB64 = encodeBase64(repeatByte(9, 32));
      const h = createHarness(otherKeyB64);
      h.channel.start();
      h.channel.handleMessage(SESSION_READY_JSON);
      expect(h.socket.sent.length).assertEqual(1);
      expect(h.readyAccepted[0]).assertFalse();
      expect(h.errors.length).assertEqual(1);
      expect(h.errors[0] instanceof PairedE2EEHostKeyMismatchError).assertTrue();
    });

    it('physical_channel_tolerates_isolated_bad_frames_then_fails_on_desync', 0, () => {
      const h = createHarness();
      h.channel.start();
      h.channel.handleMessage(SESSION_READY_JSON);
      h.channel.handleMessage(HOST_AUTH_ACK_B64);
      expect(h.authenticated[0]).assertTrue();

      for (let i = 0; i < 4; i++) {
        h.channel.handleMessage('bad-noise');
      }
      h.channel.handleMessage(HOST_TEXT1_B64);
      expect(h.texts.length).assertEqual(1);
      expect(h.errors.length).assertEqual(0);

      for (let i = 0; i < 5; i++) {
        h.channel.handleMessage('bad-noise');
      }
      expect(h.errors.length).assertEqual(1);
      expect(h.errors[0].message).assertEqual('Too many E2EE v2 decryption failures');
    });

    it('physical_channel_queues_under_backpressure_and_flushes_in_order', 0, () => {
      const h = createHarness();
      h.channel.start();
      h.channel.handleMessage(SESSION_READY_JSON);
      h.channel.handleMessage(HOST_AUTH_ACK_B64);
      h.socket.bufferedAmount = 9 * 1024 * 1024;
      expect(h.channel.sendText('to-desktop')).assertTrue();
      expect(h.channel.queuedBytes() > 0).assertTrue();
      expect(h.socket.sent.length).assertEqual(2);

      h.socket.bufferedAmount = 0;
      h.channel.flushOutbound();
      expect(h.channel.queuedBytes()).assertEqual(0);
      expect(h.socket.sent.length).assertEqual(3);
      expect(h.socket.sent[2]).assertEqual(MOBILE_TEXT1_B64);
    });

    it('physical_channel_dispose_ignores_later_frames_and_send', 0, () => {
      const h = createHarness();
      h.channel.start();
      h.channel.handleMessage(SESSION_READY_JSON);
      h.channel.handleMessage(HOST_AUTH_ACK_B64);
      h.channel.dispose();
      h.channel.handleMessage(HOST_TEXT1_B64);
      expect(h.texts.length).assertEqual(0);
      expect(h.channel.sendText('after-dispose')).assertFalse();
    });
  });
}
