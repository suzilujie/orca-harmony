import { describe, it, expect } from '@ohos/hypium';
import {
  DeviceCredentialInstallStatus,
  PairingGetEndpointsResult,
  PendingRelayResumeCredential,
  RelayResumeEndpoint,
  RelayResumeInstallResult,
  RelayRpcRequest,
  confirmRelayResume,
  hashRelayCredential,
  installRelayResumeCredential,
  mintRelayResumeCredential,
  parsePairingGetEndpointsResult
} from '../../../main/ets/common/relay/relay-credential';

const ENDPOINT_JSON = '{"v":1,"directorUrl":"https://director.relay.onorca.dev",' +
  '"cellUrl":"https://relay-c1.onorca.dev","assignmentEpoch":2,' +
  '"relayHostId":"AbCdEfGhIjKlMnOp","e2eeFraming":2}';
const INSTALLED_JSON = '{"v":1,"reqId":"req-1","authorizationMode":"relay-basis",' +
  '"currentVersion":1,"resumeExpiresAt":1800000000000}';
const COMMITTED_JSON = '{"v":1,"relay":' + ENDPOINT_JSON + ',"installStatus":{"v":1,"reqId":"req-1",' +
  '"state":"committed","result":' + INSTALLED_JSON + '}}';

interface RpcCall {
  method: string;
  params: Object | null | undefined;
}

class FakeRpc {
  calls: RpcCall[] = [];
  responses: (Object | null)[] = [];
  failure: Error | null = null;

  request(method: string, params?: Object | null): Promise<Object | null> {
    const call: RpcCall = { method: method, params: params };
    this.calls.push(call);
    if (this.failure !== null) {
      return Promise.reject(this.failure);
    }
    const next = this.responses.shift();
    return Promise.resolve(next !== undefined ? next : null);
  }
}

function portOf(rpc: FakeRpc): RelayRpcRequest {
  return (method: string, params?: Object | null): Promise<Object | null> => rpc.request(method, params);
}

function jsonObject(text: string): Object {
  return JSON.parse(text) as Object;
}

function pendingCredential(): PendingRelayResumeCredential {
  return {
    token: 'resume-token',
    hash: 'hash-1',
    reqId: 'req-1'
  };
}

async function errorOf(action: () => Promise<Object>): Promise<Error> {
  try {
    await action();
  } catch (error) {
    return error as Error;
  }
  return new Error('expected rejection');
}

export default function relayCredentialTest() {
  describe('RelayCredential', () => {
    it('hashes_token_text_with_sha256_base64url', 0, () => {
      expect(hashRelayCredential('relay-resume-token-test-vector'))
        .assertEqual('6f0nkhhFAZMNADsR3wnfxbavMWYwlVyJA-daQVZDep8');
    });

    it('mints_32_byte_random_token_and_only_keeps_hash', 0, () => {
      const bytes = new Uint8Array(32);
      for (let i = 0; i < 32; i++) {
        bytes[i] = i;
      }
      const minted = mintRelayResumeCredential((length: number): Uint8Array => {
        expect(length).assertEqual(32);
        return bytes;
      });
      expect(minted.token).assertEqual('AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8');
      expect(minted.hash).assertEqual('6oZqdX5MOLq_qBJ8vppAnT4fk6AP8UiP9zX8-Rev_9A');
      expect(minted.hash).assertEqual(hashRelayCredential(minted.token));
      expect(minted.token.length).assertEqual(43);
      expect(minted.token.indexOf('=')).assertEqual(-1);
      const live = mintRelayResumeCredential();
      expect(live.token.length).assertEqual(43);
      expect(live.hash.length).assertEqual(43);
      expect(live.hash).assertEqual(hashRelayCredential(live.token));
      expect(live.token === minted.token).assertFalse();
    });

    it('parses_endpoints_and_rejects_non_strict_shapes', 0, () => {
      const parsed: PairingGetEndpointsResult | null = parsePairingGetEndpointsResult(jsonObject(COMMITTED_JSON));
      if (parsed === null) {
        throw new Error('expected endpoints result');
      }
      expect(parsed.v).assertEqual(1);
      expect((parsed.relay as RelayResumeEndpoint).cellUrl).assertEqual('https://relay-c1.onorca.dev');
      expect((parsed.installStatus as DeviceCredentialInstallStatus).state).assertEqual('committed');

      const bare = parsePairingGetEndpointsResult(jsonObject('{"v":1,"relay":null,"extra":true}'));
      expect(bare !== null).assertTrue();
      if (bare !== null) {
        expect(bare.relay).assertNull();
      }

      expect(parsePairingGetEndpointsResult(jsonObject('{"v":2,"relay":null}'))).assertNull();
      expect(parsePairingGetEndpointsResult(jsonObject('{"v":1}'))).assertNull();
      expect(parsePairingGetEndpointsResult(jsonObject('{"v":1,"relay":null,"installStatus":' +
        '{"v":1,"reqId":"r","state":"not-found","x":1}}'))).assertNull();
      expect(parsePairingGetEndpointsResult(jsonObject('{"v":1,"relay":null,"installStatus":' +
        '{"v":1,"reqId":"r","state":"other"}}'))).assertNull();
      expect(parsePairingGetEndpointsResult(jsonObject('{"v":1,"relay":' + ENDPOINT_JSON +
        ',"resumeConfirmation":{"v":1,"reqId":"c","currentVersion":1,"acceptedAs":"current"' +
        ',"renewed":true,"resumeExpiresAt":5,"extra":1}}'))).assertNull();
    });

    it('rejects_bad_relay_endpoint_fields', 0, async () => {
      const cases: string[] = [
        ENDPOINT_JSON.replace('https://relay-c1.onorca.dev', 'http://relay-c1.onorca.dev'),
        ENDPOINT_JSON.replace('"v":1,"directorUrl"', '"v":1,"extra":1,"directorUrl"'),
        ENDPOINT_JSON.replace('"AbCdEfGhIjKlMnOp"', '"short"'),
        ENDPOINT_JSON.replace('"e2eeFraming":2', '"e2eeFraming":1'),
        ENDPOINT_JSON.replace('"assignmentEpoch":2', '"assignmentEpoch":-2')
      ];
      for (let i = 0; i < cases.length; i++) {
        const result = parsePairingGetEndpointsResult(jsonObject('{"v":1,"relay":' + cases[i] + '}'));
        expect(result).assertNull();
      }
    });

    it('installs_resume_credential_only_after_committed_recheck', 0, async () => {
      const rpc = new FakeRpc();
      const relayOnly: Object = jsonObject('{"v":1,"relay":' + ENDPOINT_JSON + '}');
      const installed: Object = jsonObject(INSTALLED_JSON);
      const committed: Object = jsonObject(COMMITTED_JSON);
      rpc.responses = [relayOnly, installed, committed];
      const result: RelayResumeInstallResult = await installRelayResumeCredential(portOf(rpc), pendingCredential());
      expect(result.installed.currentVersion).assertEqual(1);
      expect(result.installed.authorizationMode).assertEqual('relay-basis');
      expect(result.installed.reqId).assertEqual('req-1');
      expect(result.relay.relayHostId).assertEqual('AbCdEfGhIjKlMnOp');
      expect(rpc.calls.length).assertEqual(3);
      expect(rpc.calls[0].method).assertEqual('pairing.getEndpoints');
      expect(rpc.calls[1].method).assertEqual('pairing.provisionRelay');
      expect(rpc.calls[2].method).assertEqual('pairing.getEndpoints');
      const firstParams = rpc.calls[0].params as Record<string, Object | null>;
      expect(firstParams['installReqId']).assertEqual('req-1');
      const provision = rpc.calls[1].params as Record<string, Object | null>;
      expect(provision['reqId']).assertEqual('req-1');
      expect(provision['newResumeTokenHash']).assertEqual('hash-1');
      expect(provision['expectedCurrentHash']).assertUndefined();
    });

    it('retries_install_when_not_found_and_passes_expected_hash', 0, async () => {
      const rpc = new FakeRpc();
      const notFound: Object = jsonObject('{"v":1,"relay":' + ENDPOINT_JSON +
        ',"installStatus":{"v":1,"reqId":"req-1","state":"not-found"}}');
      rpc.responses = [notFound, jsonObject(INSTALLED_JSON), jsonObject(COMMITTED_JSON)];
      const result = await installRelayResumeCredential(portOf(rpc), pendingCredential(), 'current-hash');
      expect(result.installed.graceExpiresAt).assertUndefined();
      expect(rpc.calls.length).assertEqual(3);
      const provision = rpc.calls[1].params as Record<string, Object | null>;
      expect(provision['expectedCurrentHash']).assertEqual('current-hash');
    });

    it('skips_provision_when_already_committed', 0, async () => {
      const rpc = new FakeRpc();
      rpc.responses = [jsonObject(COMMITTED_JSON)];
      const result = await installRelayResumeCredential(portOf(rpc), pendingCredential());
      expect(result.installed.currentVersion).assertEqual(1);
      expect(rpc.calls.length).assertEqual(1);
      expect(rpc.calls[0].method).assertEqual('pairing.getEndpoints');
    });

    it('fails_when_committed_result_disagrees_or_provision_reply_invalid', 0, async () => {
      const relayOnly: Object = jsonObject('{"v":1,"relay":' + ENDPOINT_JSON + '}');
      const installed: Object = jsonObject(INSTALLED_JSON);
      const rpc = new FakeRpc();
      rpc.responses = [relayOnly, installed, jsonObject(COMMITTED_JSON.replace('1800000000000', '1800000000001'))];
      const mismatch = await errorOf(() => installRelayResumeCredential(portOf(rpc), pendingCredential()));
      expect(mismatch.message).assertEqual('relay resume credential was not authoritatively committed');

      const badRpc = new FakeRpc();
      badRpc.responses = [relayOnly, jsonObject('{"v":1,"reqId":"req-1"}')];
      const invalid = await errorOf(() => installRelayResumeCredential(portOf(badRpc), pendingCredential()));
      expect(invalid.message).assertEqual('invalid relay credential install result');

      const missingRelay = new FakeRpc();
      missingRelay.responses = [jsonObject('{"v":1,"relay":null,"installStatus":{"v":1,"reqId":"req-1",' +
        '"state":"committed","result":' + INSTALLED_JSON + '}}')];
      const missing = await errorOf(() => installRelayResumeCredential(portOf(missingRelay), pendingCredential()));
      expect(missing.message).assertEqual('relay resume credential endpoint state missing');
    });

    it('confirms_resume_with_matching_relay_host_and_rejects_others', 0, async () => {
      const confirmation: Object = jsonObject('{"v":1,"relay":' + ENDPOINT_JSON +
        ',"resumeConfirmation":{"v":1,"reqId":"confirm-1","currentVersion":1,"acceptedAs":"grace",' +
        '"renewed":true,"resumeExpiresAt":1900000000000,"graceExpiresAt":1900000000100}}');
      const rpc = new FakeRpc();
      rpc.responses = [confirmation];
      const result = await confirmRelayResume(portOf(rpc), 'confirm-1', 'AbCdEfGhIjKlMnOp');
      expect(result.currentVersion).assertEqual(1);
      expect(result.acceptedAs).assertEqual('grace');
      expect(result.renewed).assertTrue();
      expect(result.graceExpiresAt).assertEqual(1900000000100);
      const params = rpc.calls[0].params as Record<string, Object | null>;
      expect(params['resumeConfirmReqId']).assertEqual('confirm-1');

      const wrongHost = new FakeRpc();
      wrongHost.responses = [confirmation];
      const wrongError = await errorOf(() => confirmRelayResume(portOf(wrongHost), 'confirm-1', 'WrongHostId12345'));
      expect(wrongError.message).assertEqual('relay resume confirmation missing');

      const missingConfirm = new FakeRpc();
      missingConfirm.responses = [jsonObject('{"v":1,"relay":' + ENDPOINT_JSON + '}')];
      const missingError = await errorOf(() => confirmRelayResume(portOf(missingConfirm), 'confirm-1', 'AbCdEfGhIjKlMnOp'));
      expect(missingError.message).assertEqual('relay resume confirmation missing');

      const invalidResult = new FakeRpc();
      invalidResult.responses = [jsonObject('{"v":2,"relay":null}')];
      const invalidError = await errorOf(() => confirmRelayResume(portOf(invalidResult), 'confirm-1', 'AbCdEfGhIjKlMnOp'));
      expect(invalidError.message).assertEqual('invalid pairing endpoint result');
    });
  });
}
