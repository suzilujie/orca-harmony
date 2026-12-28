import { describe, it, expect } from '@ohos/hypium';
import {
  decodeBase64,
  encodeBase64
} from '../../../main/ets/common/e2ee/e2ee-codec';
import { derivePairedE2EEV2KeySchedule } from '../../../main/ets/common/e2ee/e2ee-hkdf';
import {
  encodeMobileE2EEV2Transcript,
  MobileE2EEV2Hello,
  validateMobileE2EEV2Handshake
} from '../../../main/ets/common/e2ee/e2ee-v2-contract';
import {
  PairedE2EEV2ClientSession,
  PairedE2EEV2ReadyResult
} from '../../../main/ets/common/e2ee/e2ee-v2-client-session';
import { MobileE2EEV2Cipher } from '../../../main/ets/common/e2ee/e2ee-v2-framing';
import { PairedE2EEKeyPair } from '../../../main/ets/common/e2ee/e2ee-x25519';
import { HARMONY_PAIRED_E2EE_PRIMITIVES } from '../../../main/ets/common/e2ee/paired-e2ee-primitives';

// 向量来源：主机端 mobile-e2ee-v2-fixtures.ts（MOBILE_E2EE_V2_VECTOR）与本仓库 Node 契约/帧算法生成。
const FIXTURE_HELLO_JSON = '{"type":"e2ee_hello","v":2,"clientPublicKeyB64":"AQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQE=","clientNonceB64":"AgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgI=","capabilities":{"framing":[2],"payloadKinds":["text","binary"]},"context":{"protocol":"orca-mobile-e2ee","initiator":"mobile","responder":"desktop","transport":"relay","relayHostId":"AbCdEf0123_-xyZ9"}}';
const FIXTURE_READY_JSON = '{"type":"e2ee_ready","v":2,"desktopPublicKeyB64":"AwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwMDAwM=","clientNonceB64":"AgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgI=","desktopNonceB64":"BAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQ=","selection":{"framing":2,"payloadKinds":["text","binary"]},"context":{"protocol":"orca-mobile-e2ee","initiator":"mobile","responder":"desktop","transport":"relay","relayHostId":"AbCdEf0123_-xyZ9"}}';

const SESSION_HELLO_JSON = '{"type":"e2ee_hello","v":2,"clientPublicKeyB64":"hSDwCYkwp1R0i33ctD73Wg2/Og0mOBr066SpjqqbTmo=","clientNonceB64":"AgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgI=","capabilities":{"framing":[2],"payloadKinds":["text","binary"],"ciphers":["aes-256-gcm"]},"context":{"protocol":"orca-mobile-e2ee","initiator":"mobile","responder":"desktop","transport":"direct"}}';
const SESSION_READY_JSON = '{"type":"e2ee_ready","v":2,"desktopPublicKeyB64":"3p7bfXt9wbTTW2HC7OQ1Nz+DQ8hbeGdNrfx+FG+IK08=","clientNonceB64":"AgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgI=","desktopNonceB64":"BAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQ=","selection":{"framing":2,"payloadKinds":["text","binary"],"cipher":"aes-256-gcm"},"context":{"protocol":"orca-mobile-e2ee","initiator":"mobile","responder":"desktop","transport":"direct"}}';

const ALICE_PRIVATE_HEX = '77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a';
const ALICE_PUBLIC_HEX = '8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a';
const BOB_PUBLIC_HEX = 'de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f';
const BOB_PUBLIC_B64 = '3p7bfXt9wbTTW2HC7OQ1Nz+DQ8hbeGdNrfx+FG+IK08=';

const SESSION_TRANSCRIPT_HASH_B64 = 'f1IggEcE9a9rq/snrHaNTh4KvXZVYh4qfgj+8tvGBkM=';
const HOST_TEXT0_B64 = 'bp8CAgAAAAAAAAAA3k3wbL2ld9G0o0Kr8cBHIGFI9/2ai+sZsH+8Ag==';
const HOST_BIN1_B64 = 'bp8CAwAAAAAAAAABnwQuTUBxtMI4CyXFk07wlRKkf13WOPw=';
const HOST_BIN1_PAYLOAD_HEX = '000102fffe0a0d';
const MOBILE_TEXT0_B64 = 'bp8CAAAAAAAAAAAArUpJH3WLIoqPt1vGm8tWRxjdC8i7fRJakNA=';
const MOBILE_BIN1_B64 = 'bp8CAQAAAAAAAAABea/5hUjhdf4CqUw3SUMGzjbWKctb';
const MOBILE_BIN1_PAYLOAD_HEX = '09080700ff';
const MOBILE_TEXT2_EMPTY_B64 = 'bp8CAAAAAAAAAAACKhP/60wbhDtULBppBH63+Q==';

const HEX_DIGITS = '0123456789abcdef';

function repeatByte(byte: number, length: number): Uint8Array {
  const out = new Uint8Array(length);
  out.fill(byte);
  return out;
}

function bytesToHex(bytes: Uint8Array): string {
  let text = '';
  for (let i = 0; i < bytes.length; i++) {
    const value = bytes[i];
    text += HEX_DIGITS.charAt((value >> 4) & 0x0f);
    text += HEX_DIGITS.charAt(value & 0x0f);
  }
  return text;
}

function hexToBytes(hex: string): Uint8Array {
  const out = new Uint8Array(hex.length / 2);
  for (let i = 0; i < out.length; i++) {
    out[i] = parseInt(hex.substring(i * 2, i * 2 + 2), 16);
  }
  return out;
}

function throwsError(action: () => void): boolean {
  try {
    action();
    return false;
  } catch (error) {
    return true;
  }
}

function isHandshakeValid(helloJson: string, readyJson: string): boolean {
  const hello = JSON.parse(helloJson) as MobileE2EEV2Hello;
  const ready = JSON.parse(readyJson) as Object | null;
  return validateMobileE2EEV2Handshake(hello, ready) !== null;
}

function createSession(ciphers?: MobileE2EEV2Cipher[]): PairedE2EEV2ClientSession {
  const keyPair: PairedE2EEKeyPair = {
    publicKey: hexToBytes(ALICE_PUBLIC_HEX),
    secretKey: hexToBytes(ALICE_PRIVATE_HEX)
  };
  return PairedE2EEV2ClientSession.create({
    primitives: HARMONY_PAIRED_E2EE_PRIMITIVES,
    desktopPublicKeyB64: BOB_PUBLIC_B64,
    transport: 'direct',
    clientNonce: repeatByte(2, 32),
    clientKeyPair: keyPair,
    ciphers: ciphers
  });
}

export default function e2eeV2ClientSessionTest() {
  describe('E2eeV2ClientSession', () => {
    it('contract_fixture_relay_matches_mobile_vector', 0, () => {
      expect(isHandshakeValid(FIXTURE_HELLO_JSON, FIXTURE_READY_JSON)).assertTrue();

      const hello = JSON.parse(FIXTURE_HELLO_JSON) as MobileE2EEV2Hello;
      const ready = JSON.parse(FIXTURE_READY_JSON) as Object | null;
      const handshake = validateMobileE2EEV2Handshake(hello, ready);
      expect(handshake !== null).assertTrue();
      if (handshake !== null) {
        expect(handshake.hello.context.transport).assertEqual('relay');
        expect(handshake.hello.context.relayHostId === 'AbCdEf0123_-xyZ9').assertTrue();
        expect(bytesToHex(handshake.desktopPublicKey)).assertEqual(bytesToHex(repeatByte(3, 32)));
        const transcript = encodeMobileE2EEV2Transcript(handshake);
        expect(transcript.length).assertEqual(1347);
        const schedule = derivePairedE2EEV2KeySchedule({
          sharedSecret: repeatByte(5, 32),
          transcript: transcript,
          clientNonce: handshake.clientNonce,
          desktopNonce: handshake.desktopNonce
        });
        expect(bytesToHex(schedule.transcriptHash)).assertEqual('ca6385f8bbf64a223fdd59587bfb67e2373891ce9e6d85ab41df8b7a20a168e3');
        expect(bytesToHex(schedule.mobileToDesktopKey)).assertEqual('df17ff534df77fd3a30999f4e6200c8fcedefbb15d369301ca62c3cdfea9559a');
        expect(bytesToHex(schedule.desktopToMobileKey)).assertEqual('71365fcf8212a6d63caf909ee28de3c8f689682ef298a374136055e0ab1cde4a');
        expect(bytesToHex(schedule.sessionId)).assertEqual('339ae1f2bdff63481857d2813c2f19dd1f5aa4824705d5e5daeb25dae7b9196e');
      }
    });

    it('contract_rejects_malformed_handshakes', 0, () => {
      expect(isHandshakeValid(FIXTURE_HELLO_JSON, FIXTURE_READY_JSON)).assertTrue();
      // ready 多出未定义字段
      expect(isHandshakeValid(FIXTURE_HELLO_JSON,
        FIXTURE_READY_JSON.replace('"type":"e2ee_ready"', '"type":"e2ee_ready","extra":true'))).assertFalse();
      // 版本不符
      expect(isHandshakeValid(FIXTURE_HELLO_JSON,
        FIXTURE_READY_JSON.replace('"v":2', '"v":3'))).assertFalse();
      // client nonce 回显不一致
      expect(isHandshakeValid(FIXTURE_HELLO_JSON,
        FIXTURE_READY_JSON.replace(
          '"clientNonceB64":"AgICAgICAgICAgICAgICAgICAgICAgICAgICAgICAgI="',
          '"clientNonceB64":"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="'))).assertFalse();
      // nonce 不是 32 字节规范 Base64
      expect(isHandshakeValid(FIXTURE_HELLO_JSON,
        FIXTURE_READY_JSON.replace(
          '"desktopNonceB64":"BAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQEBAQ="',
          '"desktopNonceB64":"AAAA"'))).assertFalse();
      // relay 缺少 relayHostId / relayHostId 非法 / direct 多了 relayHostId
      expect(isHandshakeValid(FIXTURE_HELLO_JSON,
        FIXTURE_READY_JSON.replace(',"relayHostId":"AbCdEf0123_-xyZ9"', ''))).assertFalse();
      expect(isHandshakeValid(FIXTURE_HELLO_JSON,
        FIXTURE_READY_JSON.replace('"relayHostId":"AbCdEf0123_-xyZ9"', '"relayHostId":"AbCdEf0123_-xyZ9!"'))).assertFalse();
      expect(isHandshakeValid(SESSION_HELLO_JSON,
        SESSION_READY_JSON.replace('"transport":"direct"', '"transport":"direct","relayHostId":"AbCdEf0123_-xyZ9"'))).assertFalse();
      // hello 未提供 ciphers 时 ready 不得带 selection.cipher
      expect(isHandshakeValid(FIXTURE_HELLO_JSON,
        FIXTURE_READY_JSON.replace('"selection":{"framing":2,"payloadKinds":["text","binary"]}',
          '"selection":{"framing":2,"payloadKinds":["text","binary"],"cipher":"aes-256-gcm"}'))).assertFalse();
      // hello 提供 ciphers 时 ready 必须选其中一个
      expect(isHandshakeValid(SESSION_HELLO_JSON,
        SESSION_READY_JSON.replace('"cipher":"aes-256-gcm"', '"cipher":"xsalsa20-poly1305"'))).assertFalse();
      expect(isHandshakeValid(SESSION_HELLO_JSON,
        SESSION_READY_JSON.replace(',"cipher":"aes-256-gcm"', ''))).assertFalse();
      // payloadKinds 顺序不可调换
      expect(isHandshakeValid(SESSION_HELLO_JSON,
        SESSION_READY_JSON.replace('"payloadKinds":["text","binary"]', '"payloadKinds":["binary","text"]'))).assertFalse();
      expect(isHandshakeValid(SESSION_HELLO_JSON, SESSION_READY_JSON)).assertTrue();
    });

    it('session_hello_and_ready_match_node_vector', 0, () => {
      const session = createSession();
      expect(session.isReady).assertFalse();
      expect(JSON.stringify(session.hello)).assertEqual(SESSION_HELLO_JSON);
      expect(session.openText(HOST_TEXT0_B64) === null).assertTrue();
      expect(throwsError(() => {
        session.sealText('x');
      })).assertTrue();

      session.precomputeSharedSecret();
      const accepted: PairedE2EEV2ReadyResult = session.classifyReadyText(SESSION_READY_JSON);
      expect(accepted).assertEqual('accepted');
      expect(session.isReady).assertTrue();
      expect(session.transcriptHashB64).assertEqual(SESSION_TRANSCRIPT_HASH_B64);

      expect(session.openText(HOST_TEXT0_B64)).assertEqual('from-desktop');
      const hostBinary = session.openBinary(decodeBase64(HOST_BIN1_B64));
      expect(hostBinary !== null && bytesToHex(hostBinary) === HOST_BIN1_PAYLOAD_HEX).assertTrue();
      // 重放已消费的帧（计数已前移）被拒绝
      expect(session.openText(HOST_TEXT0_B64) === null).assertTrue();
      expect(session.openBinary(decodeBase64(HOST_BIN1_B64)) === null).assertTrue();

      expect(session.sealText('to-desktop')).assertEqual(MOBILE_TEXT0_B64);
      const mobileBinary = session.sealBinary(hexToBytes(MOBILE_BIN1_PAYLOAD_HEX));
      expect(encodeBase64(mobileBinary)).assertEqual(MOBILE_BIN1_B64);
      expect(session.sealText('')).assertEqual(MOBILE_TEXT2_EMPTY_B64);
    });

    it('session_classifies_invalid_and_host_key_mismatch', 0, () => {
      const session = createSession();
      expect(session.classifyReadyText('not-json{')).assertEqual('invalid');
      expect(session.classifyReadyText('{}')).assertEqual('unexpected');
      expect(session.classifyReadyText('123')).assertEqual('unexpected');
      expect(session.classifyReadyText('"text"')).assertEqual('unexpected');

      const otherHostKeyB64 = encodeBase64(repeatByte(9, 32));
      const mismatchReady = SESSION_READY_JSON.replace(BOB_PUBLIC_B64, otherHostKeyB64);
      expect(session.classifyReadyText(mismatchReady)).assertEqual('host_key_mismatch');
      expect(session.isReady).assertFalse();
      expect(throwsError(() => {
        session.sealText('still-locked');
      })).assertTrue();

      expect(session.acceptReadyText(SESSION_READY_JSON)).assertTrue();
      expect(session.isReady).assertTrue();
    });

    it('session_offers_only_aes_gcm_on_harmony', 0, () => {
      expect(throwsError(() => {
        createSession(['xsalsa20-poly1305']);
      })).assertTrue();

      const offered = createSession(['aes-256-gcm']);
      const offeredCiphers = offered.hello.capabilities.ciphers;
      expect(offeredCiphers !== undefined).assertTrue();
      if (offeredCiphers !== undefined) {
        expect(offeredCiphers.length).assertEqual(1);
        expect(offeredCiphers[0]).assertEqual('aes-256-gcm');
      }
      expect(offered.acceptReadyText(SESSION_READY_JSON)).assertTrue();

      const relaySession = PairedE2EEV2ClientSession.create({
        primitives: HARMONY_PAIRED_E2EE_PRIMITIVES,
        desktopPublicKeyB64: BOB_PUBLIC_B64,
        transport: 'relay',
        relayHostId: 'AbCdEf0123_-xyZ9',
        clientNonce: repeatByte(2, 32),
        clientKeyPair: {
          publicKey: hexToBytes(ALICE_PUBLIC_HEX),
          secretKey: hexToBytes(ALICE_PRIVATE_HEX)
        }
      });
      expect(relaySession.hello.context.transport).assertEqual('relay');
      expect(relaySession.hello.context.relayHostId === 'AbCdEf0123_-xyZ9').assertTrue();
      const relayReady = SESSION_READY_JSON.replace('"transport":"direct"',
        '"transport":"relay","relayHostId":"AbCdEf0123_-xyZ9"');
      expect(relaySession.acceptReadyText(relayReady)).assertTrue();
      // relay 上下文（多 relayHostId 字段）对应另一份 transcript 哈希，由 Node 契约单独算出。
      expect(relaySession.transcriptHashB64).assertEqual('NUonSkcBmubvzbhqvlREK5K2tIqIon6r87Kq4KwzweE=');
    });
  });
}
