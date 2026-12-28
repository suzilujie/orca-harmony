import { describe, it, expect } from '@ohos/hypium';
import {
  RELAY_CLOSE_BAD_OUTER_CREDENTIAL,
  RELAY_CLOSE_DRAINING,
  RELAY_CLOSE_HOST_OFFLINE,
  RELAY_CLOSE_LIMIT_EXCEEDED,
  RELAY_CLOSE_PEER_DROPPED,
  RELAY_CLOSE_WRONG_CELL,
  RelayMoved,
  RelayOuterError,
  RelayPhoneHello,
  encodeRelayPhoneAuthHeader,
  isRelayExplicitCredentialRejection,
  isRelayGoingAway,
  isRelayHostOffline,
  parseRelayMovedText,
  parseRelayPhoneHelloText,
  relayConnectWebSocketUrl,
  relayHostCloseReasonFrom,
  relayOriginKind,
  toBase64Url
} from '../../../main/ets/common/relay/relay-protocol';

function requireHello(text: string): RelayPhoneHello {
  const hello = parseRelayPhoneHelloText(text);
  if (hello === null) {
    throw new Error('expected a valid relay hello');
  }
  return hello;
}

function requireMoved(text: string): RelayMoved {
  const moved = parseRelayMovedText(text);
  if (moved === null) {
    throw new Error('expected a valid relay moved frame');
  }
  return moved;
}

export default function relayProtocolTest() {
  describe('RelayProtocol', () => {
    it('builds_relay_connect_url_from_https_origin', 0, () => {
      expect(relayConnectWebSocketUrl('https://edge.relay.onorca.dev', 'AbCdEfGhIjKlMnOp'))
        .assertEqual('wss://edge.relay.onorca.dev/v1/connect/AbCdEfGhIjKlMnOp');
      expect(relayConnectWebSocketUrl('https://relay-c1.onorca.dev:8443', 'id+/='))
        .assertEqual('wss://relay-c1.onorca.dev:8443/v1/connect/id%2B%2F%3D');
      expect(relayConnectWebSocketUrl('https://director.relay.onorca.dev', 'host'))
        .assertEqual('wss://director.relay.onorca.dev/v1/connect/host');
    });

    it('rejects_non_relay_schemes_and_bad_urls', 0, () => {
      let message = '';
      try {
        relayConnectWebSocketUrl('ftp://relay.onorca.dev', 'id');
      } catch (error) {
        message = (error as Error).message;
      }
      expect(message).assertEqual('Invalid relay URL protocol');
    });

    it('encodes_auth_header_and_base64url', 0, () => {
      expect(encodeRelayPhoneAuthHeader('tok')).assertEqual('Bearer tok');
      expect(toBase64Url('a+b/c=')).assertEqual('a-b_c');
      expect(toBase64Url('AAECAw==')).assertEqual('AAECAw');
      expect(toBase64Url('Zm9v')).assertEqual('Zm9v');
    });

    it('parses_strict_invite_hello', 0, () => {
      const hello = requireHello(
        '{"type":"relay-hello","ok":true,"credentialKind":"invite","leaseExpiresAt":1700000000000}'
      );
      expect(hello.ok).assertTrue();
      expect(hello.credentialKind).assertEqual('invite');
      expect(hello.leaseExpiresAt).assertEqual(1700000000000);
      expect(hello.e2eeHelloForwarded).assertUndefined();
      const forwarded = requireHello(
        '{"type":"relay-hello","ok":true,"credentialKind":"invite","leaseExpiresAt":5,"e2eeHelloForwarded":true}'
      );
      expect(forwarded.e2eeHelloForwarded).assertTrue();
    });

    it('parses_strict_resume_hello', 0, () => {
      const text = '{"type":"relay-hello","ok":true,"credentialKind":"resume","leaseExpiresAt":10,' +
        '"acceptedCredentialVersion":3,"acceptedAs":"grace","resumeExpiresAt":20,"graceExpiresAt":30,' +
        '"e2eeHelloForwarded":false}';
      const hello = requireHello(text);
      expect(hello.credentialKind).assertEqual('resume');
      expect(hello.acceptedCredentialVersion).assertEqual(3);
      expect(hello.acceptedAs).assertEqual('grace');
      expect(hello.resumeExpiresAt).assertEqual(20);
      expect(hello.graceExpiresAt).assertEqual(30);
      expect(hello.e2eeHelloForwarded).assertFalse();
    });

    it('parses_rejected_hello_and_rejects_bad_code', 0, () => {
      const rejected = requireHello('{"type":"relay-hello","ok":false,"code":4401}');
      expect(rejected.ok).assertFalse();
      expect(rejected.code).assertEqual(4401);
      expect(parseRelayPhoneHelloText('{"type":"relay-hello","ok":false,"code":3999}')).assertNull();
      expect(parseRelayPhoneHelloText('{"type":"relay-hello","ok":false,"code":5000}')).assertNull();
      expect(parseRelayPhoneHelloText('{"type":"relay-hello","ok":false,"code":4401,"extra":1}')).assertNull();
    });

    it('rejects_unknown_or_invalid_hello_fields', 0, () => {
      expect(parseRelayPhoneHelloText('{"type":"relay-hello","ok":true,"credentialKind":"invite",' +
        '"leaseExpiresAt":1,"extra":true}')).assertNull();
      expect(parseRelayPhoneHelloText('{"type":"relay-hello","ok":true,"credentialKind":"other",' +
        '"leaseExpiresAt":1}')).assertNull();
      expect(parseRelayPhoneHelloText('{"type":"relay-hello","ok":true,"credentialKind":"invite"}')).assertNull();
      expect(parseRelayPhoneHelloText('{"type":"relay-hello","ok":true,"credentialKind":"invite",' +
        '"leaseExpiresAt":-1}')).assertNull();
      expect(parseRelayPhoneHelloText('{"type":"relay-hello","ok":true,"credentialKind":"invite",' +
        '"leaseExpiresAt":1,"e2eeHelloForwarded":"yes"}')).assertNull();
      expect(parseRelayPhoneHelloText('{"type":"relay-hello","ok":true,"credentialKind":"resume",' +
        '"leaseExpiresAt":1,"acceptedCredentialVersion":1,"acceptedAs":"current","resumeExpiresAt":2,' +
        '"extra":1}')).assertNull();
      expect(parseRelayPhoneHelloText('not json')).assertNull();
      expect(parseRelayPhoneHelloText('[]')).assertNull();
    });

    it('parses_strict_relay_moved', 0, () => {
      const moved = requireMoved(
        '{"type":"relay-moved","v":1,"cellUrl":"https://relay-c2.onorca.dev","assignmentEpoch":4}'
      );
      expect(moved.cellUrl).assertEqual('https://relay-c2.onorca.dev');
      expect(moved.assignmentEpoch).assertEqual(4);
      expect(parseRelayMovedText(
        '{"type":"relay-moved","v":1,"cellUrl":"https://relay-c2.onorca.dev","assignmentEpoch":4,"x":1}'
      )).assertNull();
      expect(parseRelayMovedText(
        '{"type":"relay-moved","v":2,"cellUrl":"https://relay-c2.onorca.dev","assignmentEpoch":4}'
      )).assertNull();
      expect(parseRelayMovedText(
        '{"type":"relay-moved","v":1,"cellUrl":"http://relay-c2.onorca.dev","assignmentEpoch":4}'
      )).assertNull();
      expect(parseRelayMovedText(
        '{"type":"relay-moved","v":1,"cellUrl":"https://relay-c2.onorca.dev/path","assignmentEpoch":4}'
      )).assertNull();
      expect(parseRelayMovedText(
        '{"type":"relay-moved","v":1,"cellUrl":"https://relay-c2.onorca.dev","assignmentEpoch":-1}'
      )).assertNull();
    });

    it('classifies_origin_kind_and_host_close_reason', 0, () => {
      expect(relayOriginKind('https://edge.relay.onorca.dev')).assertEqual('edge');
      expect(relayOriginKind('https://relay-c12.onorca.dev')).assertEqual('cell');
      expect(relayOriginKind('https://director.relay.onorca.dev', 'https://director.relay.onorca.dev'))
        .assertEqual('director');
      expect(relayOriginKind('https://relay-c12.onorca.dev', 'https://director.relay.onorca.dev'))
        .assertEqual('cell');
      expect(relayOriginKind('https://other.example.com')).assertEqual('other');
      expect(relayHostCloseReasonFrom('signed-out')).assertEqual('signed-out');
      expect(relayHostCloseReasonFrom('signed-out ')).assertNull();
      expect(relayHostCloseReasonFrom('')).assertNull();
    });

    it('classifies_outer_error_predicates', 0, () => {
      const rejected = new RelayOuterError(
        RELAY_CLOSE_BAD_OUTER_CREDENTIAL, true, 'invalid invite', 'edge'
      );
      expect(rejected.code).assertEqual(4401);
      expect(rejected.message).assertEqual('relay_outer_4401');
      expect(rejected.rejectedByRelayHello).assertTrue();
      expect(rejected.closeReason).assertEqual('invalid invite');
      expect(rejected.originKind).assertEqual('edge');
      expect(isRelayExplicitCredentialRejection(rejected)).assertTrue();
      expect(isRelayHostOffline(rejected)).assertFalse();
      expect(isRelayGoingAway(rejected)).assertFalse();

      const bare4401 = new RelayOuterError(4401, false, 'hello timeout', 'cell');
      expect(isRelayExplicitCredentialRejection(bare4401)).assertFalse();

      const offline = new RelayOuterError(RELAY_CLOSE_HOST_OFFLINE, false, '', 'cell');
      expect(isRelayHostOffline(offline)).assertTrue();
      const goingAway = new RelayOuterError(1001, false, '', 'cell');
      expect(isRelayGoingAway(goingAway)).assertTrue();
      expect(isRelayExplicitCredentialRejection(new Error('x'))).assertFalse();
      expect(RELAY_CLOSE_PEER_DROPPED).assertEqual(4408);
      expect(RELAY_CLOSE_WRONG_CELL).assertEqual(4409);
      expect(RELAY_CLOSE_LIMIT_EXCEEDED).assertEqual(4429);
      expect(RELAY_CLOSE_DRAINING).assertEqual(4503);
    });
  });
}
