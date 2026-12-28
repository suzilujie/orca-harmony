import { describe, it, expect } from '@ohos/hypium';
import { encodeBase64, encodeUtf8 } from '../../../main/ets/common/e2ee/e2ee-codec';
import {
  normalizePairingBase64,
  parsePairingCode,
  parsePairingCodeDetailed,
  ParsePairingCodeDetailedResult
} from '../../../main/ets/common/pairing/pairing-code';

const PAIRING_CODE = 'eyJ2IjoyLCJlbmRwb2ludCI6IndzOi8vMTkyLjE2OC4xLjEwOjY3NjgiLCJkZXZpY2VUb2tlbiI6Im1vY2stZGV2aWNlLXRva2VuIiwicHVibGljS2V5QjY0IjoiM3A3YmZYdDl3YlRUVzJIQzdPUTFOeitEUThoYmVHZE5yZngrRkcrSUswOD0iLCJwYWlyZWREZXZpY2VJZCI6InBob25lLTEiLCJzY29wZSI6InJ1bnRpbWUiLCJob3N0RGVzY3JpcHRvciI6eyJpbnN0YWxsYXRpb25JZCI6IjEyM2U0NTY3LWU4OWItNDJkMy1hNDU2LTQyNjYxNDE3NDAwMCIsIm1hY2hpbmVCaW5kaW5nIjoiQUJDREVGR0hJSktMTU5PUFFSU1RVVldYWVphYmNkZWZnaGlqa2xtbm9wcSJ9fQ';
const PAIRING_URL = 'orca://pair?code=' + PAIRING_CODE;
const BOB_PUBLIC_B64 = '3p7bfXt9wbTTW2HC7OQ1Nz+DQ8hbeGdNrfx+FG+IK08=';

function encodeOfferJson(json: string): string {
  const standard = encodeBase64(encodeUtf8(json));
  let out = '';
  for (let i = 0; i < standard.length; i++) {
    const ch = standard.charAt(i);
    if (ch === '=') {
      continue;
    }
    out += ch === '+' ? '-' : (ch === '/' ? '_' : ch);
  }
  return out;
}

function relayOfferJson(inviteExpiresAt: number, extra: string = ''): string {
  const relay = '{"v":1,"directorUrl":"https://relay.example.com",' +
    '"cellUrl":"https://cell.example.com:8443","assignmentEpoch":7,' +
    '"relayHostId":"AbCdEf0123_-xyZ9","inviteToken":"' + 'A'.repeat(43) + '",' +
    '"e2eeFraming":2,"inviteExpiresAt":' + inviteExpiresAt + '}';
  return '{"v":2,"endpoint":"ws://192.168.1.10:6768","deviceToken":"tok",' +
    '"publicKeyB64":"' + BOB_PUBLIC_B64 + '","relay":' + relay + extra + '}';
}

function throwsError(action: () => void): boolean {
  try {
    action();
    return false;
  } catch (error) {
    return true;
  }
}

export default function pairingCodeTest() {
  describe('PairingCode', () => {
    it('parses_shared_contract_offer_vector_from_url_code_and_fragment', 0, () => {
      const fromUrl: ParsePairingCodeDetailedResult = parsePairingCodeDetailed(PAIRING_URL, 1000);
      expect(fromUrl.ok).assertTrue();
      expect(fromUrl.offer !== undefined).assertTrue();
      if (fromUrl.offer !== undefined) {
        expect(fromUrl.offer.v).assertEqual(2);
        expect(fromUrl.offer.endpoint).assertEqual('ws://192.168.1.10:6768');
        expect(fromUrl.offer.deviceToken).assertEqual('mock-device-token');
        expect(fromUrl.offer.publicKeyB64).assertEqual(BOB_PUBLIC_B64);
        expect(fromUrl.offer.pairedDeviceId).assertEqual('phone-1');
        expect(fromUrl.offer.scope).assertEqual('runtime');
        expect(fromUrl.offer.hostDescriptor !== undefined).assertTrue();
        if (fromUrl.offer.hostDescriptor !== undefined) {
          expect(fromUrl.offer.hostDescriptor.installationId)
            .assertEqual('123e4567-e89b-42d3-a456-426614174000');
          expect(fromUrl.offer.hostDescriptor.machineBinding)
            .assertEqual('ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopq');
        }
      }

      const fromBare = parsePairingCode(PAIRING_CODE, 1000);
      expect(fromBare !== null).assertTrue();
      if (fromBare !== null) {
        expect(fromBare.endpoint).assertEqual('ws://192.168.1.10:6768');
      }
      const fromFragment = parsePairingCode('orca://pair#' + PAIRING_CODE, 1000);
      expect(fromFragment !== null).assertTrue();
      expect(parsePairingCode('  ' + PAIRING_URL + '  ', 1000) !== null).assertTrue();
    });

    it('normalizes_base64url_and_rejects_invalid_alphabet_or_length', 0, () => {
      expect(normalizePairingBase64('AQ')).assertEqual('AQ==');
      expect(normalizePairingBase64('AQ==')).assertEqual('AQ==');
      expect(normalizePairingBase64('-_-_')).assertEqual('+/+/');
      expect(throwsError(() => {
        normalizePairingBase64('A');
      })).assertTrue();
      expect(throwsError(() => {
        normalizePairingBase64('A===');
      })).assertTrue();
      expect(throwsError(() => {
        normalizePairingBase64('ab$c');
      })).assertTrue();
      expect(throwsError(() => {
        normalizePairingBase64('');
      })).assertTrue();
    });

    it('classifies_input_failures_like_shared_parser', 0, () => {
      expect(parsePairingCodeDetailed('', 1000).reason).assertEqual('empty');
      expect(parsePairingCodeDetailed('"' + PAIRING_URL + '"', 1000).reason)
        .assertEqual('extra-text-or-quotes');
      expect(parsePairingCodeDetailed('prefix ' + PAIRING_URL, 1000).reason)
        .assertEqual('extra-text-or-quotes');
      expect(parsePairingCodeDetailed('https://example.com', 1000).reason).assertEqual('invalid-input');
      expect(parsePairingCodeDetailed('orca://pairing?code=' + PAIRING_CODE, 1000).reason)
        .assertEqual('invalid-input');
      expect(parsePairingCodeDetailed(PAIRING_URL.substring(0, PAIRING_URL.length - 12), 1000).reason)
        .assertEqual('incomplete-code');
      expect(parsePairingCodeDetailed(encodeOfferJson('not-json'), 1000).reason).assertEqual('invalid-input');
      expect(parsePairingCodeDetailed(PAIRING_URL.replace('code=', 'code= '), 1000).reason)
        .assertEqual('whitespace-in-code');
    });

    it('classifies_schema_failures_mobile_version_expired_and_payload', 0, () => {
      const mobileOnly = encodeOfferJson('{"v":2,"endpoint":"ws://x","deviceToken":"t","scope":"mobile"}');
      expect(parsePairingCodeDetailed(mobileOnly, 1000).reason).assertEqual('mobile-only');

      const mobileOffer = encodeOfferJson('{"v":2,"endpoint":"ws://x","deviceToken":"t",' +
        '"publicKeyB64":"k","scope":"mobile"}');
      const mobileResult = parsePairingCodeDetailed(mobileOffer, 1000);
      expect(mobileResult.ok).assertTrue();
      if (mobileResult.offer !== undefined) {
        expect(mobileResult.offer.scope).assertEqual('mobile');
      }

      const oldVersion = encodeOfferJson('{"v":3,"endpoint":"ws://x","deviceToken":"t","publicKeyB64":"k"}');
      expect(parsePairingCodeDetailed(oldVersion, 1000).reason).assertEqual('unsupported-version');

      const expired = encodeOfferJson(relayOfferJson(999));
      expect(parsePairingCodeDetailed(expired, 1000).reason).assertEqual('expired-link');

      const incompatible = encodeOfferJson('{"v":2,"endpoint":"ws://x"}');
      expect(parsePairingCodeDetailed(incompatible, 1000).reason).assertEqual('incompatible-payload');
      expect(parsePairingCode(PAIRING_URL.substring(0, PAIRING_URL.length - 12), 1000) === null).assertTrue();
    });

    it('validates_relay_invite_and_drops_invalid_host_descriptor', 0, () => {
      const now = 1000000;
      const valid = encodeOfferJson(relayOfferJson(now + 60000));
      const result = parsePairingCodeDetailed(valid, now);
      expect(result.ok).assertTrue();
      if (result.offer !== undefined) {
        expect(result.offer.relay !== undefined).assertTrue();
        if (result.offer.relay !== undefined) {
          expect(result.offer.relay.relayHostId).assertEqual('AbCdEf0123_-xyZ9');
          expect(result.offer.relay.inviteExpiresAt).assertEqual(now + 60000);
          expect(result.offer.relay.cellUrl).assertEqual('https://cell.example.com:8443');
        }
      }

      const tooFar = encodeOfferJson(relayOfferJson(now + 11 * 60 * 1000));
      expect(parsePairingCodeDetailed(tooFar, now).ok).assertFalse();
      const runtimeRelay = encodeOfferJson(relayOfferJson(now + 60000, ',"scope":"runtime"'));
      expect(parsePairingCodeDetailed(runtimeRelay, now).ok).assertFalse();

      const badRelayUrl = relayOfferJson(now + 60000).replace(
        'https://relay.example.com', 'https://relay.example.com/path');
      expect(parsePairingCodeDetailed(encodeOfferJson(badRelayUrl), now).ok).assertFalse();
      const httpRelay = relayOfferJson(now + 60000).replace(
        'https://cell.example.com:8443', 'http://cell.example.com');
      expect(parsePairingCodeDetailed(encodeOfferJson(httpRelay), now).ok).assertFalse();
      const badKey = relayOfferJson(now + 60000).replace(BOB_PUBLIC_B64, 'not-a-32-byte-key');
      expect(parsePairingCodeDetailed(encodeOfferJson(badKey), now).ok).assertFalse();

      const badDescriptorJson = '{"v":2,"endpoint":"ws://x","deviceToken":"t",' +
        '"publicKeyB64":"' + BOB_PUBLIC_B64 + '","hostDescriptor":{"installationId":"bad"}}';
      const descriptorOffer = parsePairingCodeDetailed(encodeOfferJson(badDescriptorJson), now);
      expect(descriptorOffer.ok).assertTrue();
      if (descriptorOffer.offer !== undefined) {
        expect(descriptorOffer.offer.hostDescriptor === undefined).assertTrue();
      }
    });
  });
}
