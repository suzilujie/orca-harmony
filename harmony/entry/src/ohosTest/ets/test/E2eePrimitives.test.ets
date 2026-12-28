import { describe, it, expect } from '@ohos/hypium';
import { equalBytes } from '../../../main/ets/common/e2ee/e2ee-bytes';
import {
  decodeBase64,
  decodeCanonicalBase64,
  decodeUtf8,
  encodeBase64,
  encodeUtf8
} from '../../../main/ets/common/e2ee/e2ee-codec';
import { randomBytes } from '../../../main/ets/common/e2ee/e2ee-random';
import {
  derivePairedE2EESharedKey,
  deriveX25519SharedKey,
  generateX25519KeyPair,
  publicKeyFromBase64,
  publicKeyToBase64
} from '../../../main/ets/common/e2ee/e2ee-x25519';
import { openAes256Gcm, sealAes256Gcm } from '../../../main/ets/common/e2ee/e2ee-aes-gcm';
import {
  openMobileE2EEV2Frame,
  sealMobileE2EEV2Frame,
  supportedMobileE2EEV2Ciphers
} from '../../../main/ets/common/e2ee/e2ee-v2-framing';
import { derivePairedE2EEV2KeySchedule } from '../../../main/ets/common/e2ee/e2ee-hkdf';
import { HARMONY_PAIRED_E2EE_PRIMITIVES } from '../../../main/ets/common/e2ee/paired-e2ee-primitives';

// 黄金向量来源：主机端 paired-e2ee-node-primitives.ts / mobile-e2ee-v2-framing.test.ts / RFC 7748 §6.1。
const ALICE_PRIVATE_HEX = '77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a';
const ALICE_PUBLIC_HEX = '8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a';
const BOB_PRIVATE_HEX = '5dab087e624a8a4b79e17f8b83800ee66f3bb1292618b6fd1c2f8b27ff88e0eb';
const BOB_PUBLIC_HEX = 'de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f';
const RFC7748_SHARED_HEX = '4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742';
// nacl.box.before(peerPublicKey, ownSecretKey) 输出：对 RFC 7748 原始共享密钥做 HSalsa20。
const BOX_BEFORE_SHARED_HEX = '1b27556473e985d462cd51197a9a46c76009549eac6474f206c4ee0844f68389';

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

function flipByte(source: Uint8Array, index: number): Uint8Array {
  const copy = source.slice();
  copy[index] ^= 0x01;
  return copy;
}

export default function e2eePrimitivesTest() {
  describe('E2eePrimitives', () => {
    it('base64_canonical_validation', 0, () => {
      expect(encodeBase64(encodeUtf8('ok'))).assertEqual('b2s=');
      expect(encodeBase64(new Uint8Array(0))).assertEqual('');
      expect(decodeUtf8(decodeBase64('b2s='))).assertEqual('ok');

      const decoded = decodeCanonicalBase64('b2s=');
      expect(decoded === null ? '' : decodeUtf8(decoded)).assertEqual('ok');
      expect(decodeCanonicalBase64('b2t=') === null).assertTrue();
      expect(decodeCanonicalBase64('b2s') === null).assertTrue();
      expect(decodeCanonicalBase64('b2s=AAAA') === null).assertTrue();
      expect(decodeCanonicalBase64('b2s=', 3) === null).assertTrue();
      expect(decodeCanonicalBase64('b2s=', 4) === null).assertFalse();

      const empty = decodeCanonicalBase64('');
      expect(empty !== null && empty.length === 0).assertTrue();
      const threeZero = decodeCanonicalBase64('AAAA');
      expect(threeZero !== null && bytesToHex(threeZero) === '000000').assertTrue();
    });

    it('utf8_roundtrip', 0, () => {
      const text = 'e2ee 认证 🔐';
      expect(decodeUtf8(encodeUtf8(text))).assertEqual(text);
      expect(encodeUtf8('').length).assertEqual(0);
      expect(decodeUtf8(new Uint8Array(0))).assertEqual('');
    });

    it('x25519_rfc7748_shared_secret', 0, () => {
      const alicePrivate = hexToBytes(ALICE_PRIVATE_HEX);
      const alicePublic = hexToBytes(ALICE_PUBLIC_HEX);
      const bobPrivate = hexToBytes(BOB_PRIVATE_HEX);
      const bobPublic = hexToBytes(BOB_PUBLIC_HEX);

      expect(bytesToHex(deriveX25519SharedKey(alicePrivate, bobPublic))).assertEqual(RFC7748_SHARED_HEX);
      expect(bytesToHex(deriveX25519SharedKey(bobPrivate, alicePublic))).assertEqual(RFC7748_SHARED_HEX);

      // 配对会话共享密钥必须经 nacl.box.before（HSalsa20），与主机端 deriveSharedKey 对齐。
      expect(bytesToHex(derivePairedE2EESharedKey(alicePrivate, bobPublic)))
        .assertEqual(BOX_BEFORE_SHARED_HEX);
      expect(bytesToHex(derivePairedE2EESharedKey(bobPrivate, alicePublic)))
        .assertEqual(BOX_BEFORE_SHARED_HEX);
      expect(bytesToHex(HARMONY_PAIRED_E2EE_PRIMITIVES.deriveSharedKey(alicePrivate, bobPublic)))
        .assertEqual(BOX_BEFORE_SHARED_HEX);

      const encoded = publicKeyToBase64(alicePublic);
      expect(bytesToHex(publicKeyFromBase64(encoded))).assertEqual(ALICE_PUBLIC_HEX);
      expect(throwsError(() => {
        publicKeyFromBase64(encodeBase64(repeatByte(1, 31)));
      })).assertTrue();
      expect(throwsError(() => {
        publicKeyFromBase64(encodeBase64(repeatByte(1, 34)));
      })).assertTrue();
    });

    it('x25519_generate_and_agree', 0, () => {
      const first = generateX25519KeyPair();
      const second = generateX25519KeyPair();
      expect(first.publicKey.length).assertEqual(32);
      expect(first.secretKey.length).assertEqual(32);
      expect(equalBytes(first.publicKey, second.publicKey)).assertFalse();

      const firstShared = deriveX25519SharedKey(first.secretKey, second.publicKey);
      const secondShared = deriveX25519SharedKey(second.secretKey, first.publicKey);
      expect(firstShared.length).assertEqual(32);
      expect(equalBytes(firstShared, secondShared)).assertTrue();

      const surface = HARMONY_PAIRED_E2EE_PRIMITIVES;
      expect(surface.publicKeyToBase64(first.publicKey).length).assertEqual(44);
      expect(equalBytes(surface.publicKeyFromBase64(surface.publicKeyToBase64(first.publicKey)), first.publicKey)).assertTrue();
    });

    it('random_bytes', 0, () => {
      const first = randomBytes(32);
      const second = randomBytes(32);
      expect(first.length).assertEqual(32);
      expect(equalBytes(first, second)).assertFalse();
      expect(randomBytes(0).length).assertEqual(0);
      expect(throwsError(() => {
        randomBytes(-1);
      })).assertTrue();
    });

    it('v2_key_schedule_matches_node_vector', 0, () => {
      const schedule = derivePairedE2EEV2KeySchedule({
        sharedSecret: repeatByte(5, 32),
        transcript: encodeUtf8('orca-test-transcript'),
        clientNonce: repeatByte(2, 32),
        desktopNonce: repeatByte(4, 32)
      });
      expect(bytesToHex(schedule.transcriptHash)).assertEqual('eb7c77af3b28c196902849c17948189656e79dfc84a5ecf045a470648ab1261e');
      expect(bytesToHex(schedule.mobileToDesktopKey)).assertEqual('4e23052679dd184c24c543ac6669316a219177fbb30ceb23754fe0ecade59486');
      expect(bytesToHex(schedule.desktopToMobileKey)).assertEqual('5a570379507a11953b386bda25abeac1a09d362f573280c1e34ebe32c6374722');
      expect(bytesToHex(schedule.sessionId)).assertEqual('9d7e67aeebfd922cdd0ff05c51ad4566f4ab8cff36da7a7cb5f1325ae7ca9f5f');

      const viaSurface = HARMONY_PAIRED_E2EE_PRIMITIVES.deriveV2KeySchedule({
        sharedSecret: repeatByte(5, 32),
        transcript: encodeUtf8('orca-test-transcript'),
        clientNonce: repeatByte(2, 32),
        desktopNonce: repeatByte(4, 32)
      });
      expect(equalBytes(viaSurface.sessionId, schedule.sessionId)).assertTrue();
    });

    it('aes_gcm_matches_node_vector', 0, () => {
      const key = repeatByte(7, 32);
      const payload = encodeUtf8('e2ee-auth');
      const iv = hexToBytes('080802030000000000000007');
      const aad = hexToBytes(
        '0808080808080808080808080808080808080808080808080808080808080808' +
        '01010000000000000007'
      );

      const sealed = sealAes256Gcm(payload, iv, key, aad);
      expect(encodeBase64(sealed)).assertEqual('CAgCAwAAAAAAAAAH1ZG+U6qXfGRbpt8JjlYpxifoCr1cjrMSpA==');
      const opened = openAes256Gcm(sealed, iv, key, aad);
      expect(opened === null ? '' : decodeUtf8(opened)).assertEqual('e2ee-auth');

      expect(openAes256Gcm(sealed, flipByte(iv, 0), key, aad) === null).assertTrue();
      expect(openAes256Gcm(sealed, iv, key, flipByte(aad, 41)) === null).assertTrue();
      expect(openAes256Gcm(flipByte(sealed, 12), iv, key, aad) === null).assertTrue();
      expect(openAes256Gcm(flipByte(sealed, sealed.length - 1), iv, key, aad) === null).assertTrue();

      const emptySealed = sealAes256Gcm(new Uint8Array(0), iv, key, aad);
      expect(encodeBase64(emptySealed)).assertEqual('CAgCAwAAAAAAAAAHsVugIiEpCDBdI9qMiXeqJQ==');
      const emptyOpened = openAes256Gcm(emptySealed, iv, key, aad);
      expect(emptyOpened !== null && emptyOpened.length === 0).assertTrue();
      expect(openAes256Gcm(flipByte(emptySealed, 12), iv, key, aad) === null).assertTrue();
      expect(openAes256Gcm(emptySealed, iv, key, flipByte(aad, 41)) === null).assertTrue();
    });

    it('v2_frame_matches_node_vector_and_rejects_tamper', 0, () => {
      const key = repeatByte(7, 32);
      const sessionId = repeatByte(8, 32);
      const payload = encodeUtf8('e2ee-auth');

      const authFrame = sealMobileE2EEV2Frame({
        payload: payload,
        key: key,
        sessionId: sessionId,
        direction: 'mobile-to-desktop',
        payloadKind: 'text',
        counter: 0n,
        cipher: 'aes-256-gcm'
      });
      expect(encodeBase64(authFrame)).assertEqual('CAgCAAAAAAAAAAAA+GeZ9GUS9Hr0Gu4Lpk0weX8EdKUZKZbs+A==');

      const binaryFrame = sealMobileE2EEV2Frame({
        payload: payload,
        key: key,
        sessionId: sessionId,
        direction: 'desktop-to-mobile',
        payloadKind: 'binary',
        counter: 7n,
        cipher: 'aes-256-gcm'
      });
      expect(encodeBase64(binaryFrame)).assertEqual('CAgCAwAAAAAAAAAH1ZG+U6qXfGRbpt8JjlYpxifoCr1cjrMSpA==');

      const opened = openMobileE2EEV2Frame({
        frame: authFrame,
        key: key,
        sessionId: sessionId,
        direction: 'mobile-to-desktop',
        payloadKind: 'text',
        expectedCounter: 0n,
        cipher: 'aes-256-gcm'
      });
      expect(opened === null ? '' : decodeUtf8(opened)).assertEqual('e2ee-auth');

      const rejects = (frame: Uint8Array, counter: bigint, direction: 'mobile-to-desktop' | 'desktop-to-mobile',
        kind: 'text' | 'binary', session: Uint8Array): boolean => {
        return openMobileE2EEV2Frame({
          frame: frame,
          key: key,
          sessionId: session,
          direction: direction,
          payloadKind: kind,
          expectedCounter: counter,
          cipher: 'aes-256-gcm'
        }) === null;
      };
      expect(rejects(binaryFrame, 7n, 'desktop-to-mobile', 'binary', sessionId)).assertFalse();
      expect(rejects(binaryFrame, 6n, 'desktop-to-mobile', 'binary', sessionId)).assertTrue();
      expect(rejects(binaryFrame, 8n, 'desktop-to-mobile', 'binary', sessionId)).assertTrue();
      expect(rejects(binaryFrame, 7n, 'mobile-to-desktop', 'binary', sessionId)).assertTrue();
      expect(rejects(binaryFrame, 7n, 'desktop-to-mobile', 'text', sessionId)).assertTrue();
      expect(rejects(binaryFrame, 7n, 'desktop-to-mobile', 'binary', repeatByte(9, 32))).assertTrue();
      for (const index of [0, 12, binaryFrame.length - 1]) {
        expect(rejects(flipByte(binaryFrame, index), 7n, 'desktop-to-mobile', 'binary', sessionId)).assertTrue();
      }

      const emptyFrame = sealMobileE2EEV2Frame({
        payload: new Uint8Array(0),
        key: key,
        sessionId: sessionId,
        direction: 'desktop-to-mobile',
        payloadKind: 'binary',
        counter: 7n,
        cipher: 'aes-256-gcm'
      });
      expect(encodeBase64(emptyFrame)).assertEqual('CAgCAwAAAAAAAAAHsVugIiEpCDBdI9qMiXeqJQ==');
      const emptyOpened = openMobileE2EEV2Frame({
        frame: emptyFrame,
        key: key,
        sessionId: sessionId,
        direction: 'desktop-to-mobile',
        payloadKind: 'binary',
        expectedCounter: 7n,
        cipher: 'aes-256-gcm'
      });
      expect(emptyOpened !== null && emptyOpened.length === 0).assertTrue();

      expect(throwsError(() => {
        sealMobileE2EEV2Frame({
          payload: payload,
          key: key,
          sessionId: sessionId,
          direction: 'mobile-to-desktop',
          payloadKind: 'text',
          counter: 0n,
          cipher: 'xsalsa20-poly1305'
        });
      })).assertTrue();
      expect(throwsError(() => {
        openMobileE2EEV2Frame({
          frame: authFrame,
          key: key,
          sessionId: sessionId,
          direction: 'mobile-to-desktop',
          payloadKind: 'text',
          expectedCounter: 0n,
          cipher: 'xsalsa20-poly1305'
        });
      })).assertTrue();

      const ciphers = supportedMobileE2EEV2Ciphers();
      expect(ciphers.length).assertEqual(1);
      expect(ciphers[0]).assertEqual('aes-256-gcm');
    });
  });
}
