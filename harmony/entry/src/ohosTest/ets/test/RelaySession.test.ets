import { describe, it, expect } from '@ohos/hypium';
import { PairingOffer } from '../../../main/ets/common/pairing/pairing-code';
import { hostFromPairingOffer } from '../../../main/ets/common/session/offer-adapter';
import {
  RelayDialState,
  describeRelayError,
  isRelayCredentialRejection,
  selectRelayCredential
} from '../../../main/ets/common/session/relay-session';
import { RelayCredentialCoordinator } from '../../../main/ets/common/session/relay-credential-coordinator';
import { RelayRpcRequest } from '../../../main/ets/common/relay/relay-credential';
import { RelayOuterError } from '../../../main/ets/common/relay/relay-protocol';
import { SessionController } from '../../../main/ets/common/session/session-controller';
import { PairedHost, RelayResumeCredentialRecord } from '../../../main/ets/common/store/pairing-store';
import {
  SupervisedConnection,
  SupervisedConnectionEvents
} from '../../../main/ets/common/transport/direct-connection-supervisor';
import { ReconnectPolicy } from '../../../main/ets/common/network/reconnect-policy';

const ENDPOINT_JSON = '{"v":1,"directorUrl":"https://director.relay.onorca.dev",' +
  '"cellUrl":"https://relay-c1.onorca.dev","assignmentEpoch":2,' +
  '"relayHostId":"AbCdEfGhIjKlMnOp","e2eeFraming":2}';
const DETERMINISTIC_TOKEN = 'AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8';
const DETERMINISTIC_HASH = '6oZqdX5MOLq_qBJ8vppAnT4fk6AP8UiP9zX8-Rev_9A';
const HOST_KEY_B64 = 'D6poTtKIZ7l/Smot7l34zpdOdrcBjj8iocTPJnhXDyA=';

function deterministicRandom(length: number): Uint8Array {
  const bytes = new Uint8Array(length);
  for (let i = 0; i < length; i++) {
    bytes[i] = i % 256;
  }
  return bytes;
}

function relayHost(): PairedHost {
  return {
    endpoint: 'wss://relay-c1.onorca.dev/attach',
    deviceToken: 'token-1',
    hostPublicKeyB64: HOST_KEY_B64,
    pairedDeviceId: 'dev-1',
    savedAt: 1,
    relay: {
      relayHostId: 'AbCdEfGhIjKlMnOp',
      cellUrl: 'https://relay-c1.onorca.dev',
      directorUrl: 'https://director.relay.onorca.dev',
      assignmentEpoch: 2
    },
    relayInvite: { token: 'relay-invite-test', expiresAt: 2000000000000 }
  };
}

function installedJson(reqId: string): string {
  return '{"v":1,"reqId":"' + reqId + '","authorizationMode":"relay-basis",' +
    '"currentVersion":1,"resumeExpiresAt":1800000000000}';
}

function delay(ms: number): Promise<void> {
  return new Promise<void>((resolve: () => void): void => {
    setTimeout((): void => {
      resolve();
    }, ms);
  });
}

function paramMap(params?: Object | null): Record<string, Object | null> {
  if (params === undefined || params === null) {
    const empty: Record<string, Object | null> = {};
    return empty;
  }
  return params as Record<string, Object | null>;
}

class FakeConnection implements SupervisedConnection {
  readonly events: SupervisedConnectionEvents;
  readonly sent: string[] = [];
  closed: boolean = false;

  constructor(events: SupervisedConnectionEvents) {
    this.events = events;
  }

  connect(): Promise<void> {
    return Promise.resolve();
  }

  isAuthenticated(): boolean {
    return true;
  }

  sendText(plaintext: string): boolean {
    this.sent.push(plaintext);
    return true;
  }

  close(): void {
    this.closed = true;
  }
}

class RejectingFakeConnection implements SupervisedConnection {
  connect(): Promise<void> {
    return Promise.reject(new RelayOuterError(4401, true, 'invalid invite', 'cell'));
  }

  isAuthenticated(): boolean {
    return false;
  }

  sendText(_plaintext: string): boolean {
    return false;
  }

  close(): void {
  }
}

export default function relaySessionTest() {
  describe('RelaySession', () => {
    it('offer_adapter_builds_relay_host_and_keeps_direct_rules', 0, () => {
      const relayOffer: PairingOffer = {
        v: 2,
        endpoint: 'ws://192.168.1.10:6768',
        deviceToken: 'tok',
        publicKeyB64: HOST_KEY_B64,
        relay: {
          v: 1,
          directorUrl: 'https://director.relay.onorca.dev',
          cellUrl: 'https://relay-c1.onorca.dev',
          assignmentEpoch: 7,
          relayHostId: 'AbCdEfGhIjKlMnOp',
          inviteToken: 'A'.repeat(43),
          e2eeFraming: 2,
          inviteExpiresAt: 1800000000000
        }
      };
      const outcome = hostFromPairingOffer(relayOffer, 1000);
      expect(outcome.error === null).assertTrue();
      expect(outcome.host !== null).assertTrue();
      if (outcome.host !== null) {
        const host = outcome.host;
        expect(host.savedAt).assertEqual(1000);
        expect(host.relay !== undefined).assertTrue();
        expect(host.relayInvite !== undefined).assertTrue();
        if (host.relay !== undefined && host.relayInvite !== undefined) {
          expect(host.relay.relayHostId).assertEqual('AbCdEfGhIjKlMnOp');
          expect(host.relay.assignmentEpoch).assertEqual(7);
          expect(host.relayInvite.token).assertEqual('A'.repeat(43));
          expect(host.relayInvite.expiresAt).assertEqual(1800000000000);
        }
      }

      const badDirect: PairingOffer = {
        v: 2,
        endpoint: 'https://not-ws.example.com',
        deviceToken: 'tok',
        publicKeyB64: HOST_KEY_B64
      };
      const rejected = hostFromPairingOffer(badDirect, 1000);
      expect(rejected.host === null).assertTrue();
      expect(rejected.error !== null).assertTrue();

      const direct: PairingOffer = {
        v: 2,
        endpoint: 'ws://192.168.1.10:6768',
        deviceToken: 'tok',
        publicKeyB64: HOST_KEY_B64
      };
      const ok = hostFromPairingOffer(direct, 1000);
      expect(ok.host !== null).assertTrue();
      if (ok.host !== null) {
        expect(ok.host.relay === undefined).assertTrue();
        expect(ok.host.relayInvite === undefined).assertTrue();
      }
    });

    it('selects_resume_first_then_fresh_invite_and_rejects_missing', 0, () => {
      const host = relayHost();
      const invite = selectRelayCredential(host, 1000);
      expect(invite.kind).assertEqual('invite');
      expect(invite.token).assertEqual('relay-invite-test');

      host.relayResume = {
        token: 'resume-token',
        hash: 'resume-hash',
        version: 1,
        expiresAt: 500
      };
      const resume = selectRelayCredential(host, 1000);
      expect(resume.kind).assertEqual('resume');
      expect(resume.token).assertEqual('resume-token');

      const expired = relayHost();
      expired.relayInvite = { token: 'relay-invite-test', expiresAt: 1000 };
      let expiredError = false;
      try {
        selectRelayCredential(expired, 1000);
      } catch (error) {
        expiredError = true;
      }
      expect(expiredError).assertTrue();

      const empty = relayHost();
      empty.relayInvite = undefined;
      let emptyError = false;
      try {
        selectRelayCredential(empty, 1000);
      } catch (error) {
        emptyError = true;
      }
      expect(emptyError).assertTrue();

      const direct: PairedHost = {
        endpoint: 'ws://127.0.0.1:6769',
        deviceToken: 'token-1',
        hostPublicKeyB64: HOST_KEY_B64,
        pairedDeviceId: '',
        savedAt: 1
      };
      let directError = false;
      try {
        selectRelayCredential(direct, 1000);
      } catch (error) {
        directError = true;
      }
      expect(directError).assertTrue();
    });

    it('coordinator_installs_resume_credential_from_invite', 0, async () => {
      const calls: string[] = [];
      let committed = false;
      let provisionedReqId = '';
      let provisionedHash = '';
      const request: RelayRpcRequest = (method: string, params?: Object | null): Promise<Object | null> => {
        calls.push(method);
        const map = paramMap(params);
        if (method === 'pairing.getEndpoints') {
          const reqId = typeof map['installReqId'] === 'string' ? map['installReqId'] as string : '';
          if (committed && reqId === provisionedReqId) {
            const committedJson = '{"v":1,"relay":' + ENDPOINT_JSON + ',"installStatus":{"v":1,"reqId":"' +
              reqId + '","state":"committed","result":' + installedJson(reqId) + '}}';
            return Promise.resolve(JSON.parse(committedJson) as Object);
          }
          return Promise.resolve(JSON.parse('{"v":1,"relay":' + ENDPOINT_JSON + '}') as Object);
        }
        if (method === 'pairing.provisionRelay') {
          provisionedReqId = map['reqId'] as string;
          provisionedHash = map['newResumeTokenHash'] as string;
          committed = true;
          return Promise.resolve(JSON.parse(installedJson(provisionedReqId)) as Object);
        }
        return Promise.reject(new Error('unexpected method ' + method));
      };
      const persisted: RelayResumeCredentialRecord[] = [];
      const errors: string[] = [];
      const coordinator = new RelayCredentialCoordinator({
        random: deterministicRandom,
        onCredentialPersisted: (record: RelayResumeCredentialRecord): void => {
          persisted.push(record);
        },
        onError: (error: Error): void => {
          errors.push(error.message);
        }
      });
      const selection = selectRelayCredential(relayHost(), 1000);
      const record = await coordinator.handleConnected(request, relayHost(), selection);
      expect(record !== null).assertTrue();
      expect(errors.length).assertEqual(0);
      expect(calls.join(',')).assertEqual('pairing.getEndpoints,pairing.provisionRelay,pairing.getEndpoints');
      expect(provisionedHash).assertEqual(DETERMINISTIC_HASH);
      expect(provisionedReqId.indexOf('install-') === 0).assertTrue();
      expect(persisted.length).assertEqual(1);
      if (record !== null) {
        expect(record.token).assertEqual(DETERMINISTIC_TOKEN);
        expect(record.hash).assertEqual(DETERMINISTIC_HASH);
        expect(record.version).assertEqual(1);
        expect(record.expiresAt).assertEqual(1800000000000);
      }
    });

    it('coordinator_confirms_resume_and_updates_expiry', 0, async () => {
      const calls: string[] = [];
      let confirmReqId = '';
      const request: RelayRpcRequest = (method: string, params?: Object | null): Promise<Object | null> => {
        calls.push(method);
        const map = paramMap(params);
        if (method === 'pairing.getEndpoints' && typeof map['resumeConfirmReqId'] === 'string') {
          confirmReqId = map['resumeConfirmReqId'] as string;
          const json = '{"v":1,"relay":' + ENDPOINT_JSON + ',"resumeConfirmation":{"v":1,"reqId":"' +
            confirmReqId + '","currentVersion":2,"acceptedAs":"current","renewed":true,' +
            '"resumeExpiresAt":1900000000000}}';
          return Promise.resolve(JSON.parse(json) as Object);
        }
        return Promise.reject(new Error('unexpected request'));
      };
      const host = relayHost();
      const resume: RelayResumeCredentialRecord = {
        token: 'resume-token',
        hash: 'resume-hash',
        version: 1,
        expiresAt: 100
      };
      host.relayResume = resume;
      const persisted: RelayResumeCredentialRecord[] = [];
      const coordinator = new RelayCredentialCoordinator({
        random: deterministicRandom,
        onCredentialPersisted: (record: RelayResumeCredentialRecord): void => {
          persisted.push(record);
        }
      });
      const selection = selectRelayCredential(host, 1000);
      expect(selection.kind).assertEqual('resume');
      const record = await coordinator.handleConnected(request, host, selection);
      expect(record !== null).assertTrue();
      expect(calls.length).assertEqual(1);
      expect(confirmReqId.indexOf('confirm-') === 0).assertTrue();
      expect(persisted.length).assertEqual(1);
      if (record !== null) {
        expect(record.token).assertEqual('resume-token');
        expect(record.hash).assertEqual('resume-hash');
        expect(record.version).assertEqual(2);
        expect(record.expiresAt).assertEqual(1900000000000);
      }
    });

    it('coordinator_reports_errors_and_skips_after_dispose', 0, async () => {
      const errors: string[] = [];
      const coordinator = new RelayCredentialCoordinator({
        random: deterministicRandom,
        onError: (error: Error): void => {
          errors.push(error.message);
        }
      });
      let calls = 0;
      const failing: RelayRpcRequest = (_method: string, _params?: Object | null): Promise<Object | null> => {
        calls += 1;
        return Promise.reject(new Error('boom'));
      };
      const selection = selectRelayCredential(relayHost(), 1000);
      const result = await coordinator.handleConnected(failing, relayHost(), selection);
      expect(result === null).assertTrue();
      expect(calls).assertEqual(1);
      expect(errors.length).assertEqual(1);
      expect(errors[0]).assertEqual('boom');

      coordinator.dispose();
      const afterDispose = await coordinator.handleConnected(failing, relayHost(), selection);
      expect(afterDispose === null).assertTrue();
      expect(calls).assertEqual(1);
    });

    it('session_controller_relay_installs_resume_after_connect', 0, async () => {
      const created: FakeConnection[] = [];
      const updates: PairedHost[] = [];
      const controller = new SessionController({
        host: relayHost(),
        createConnection: (events: SupervisedConnectionEvents): SupervisedConnection => {
          const conn = new FakeConnection(events);
          created.push(conn);
          return conn;
        },
        relayRandom: deterministicRandom,
        onHostUpdated: (host: PairedHost): void => {
          updates.push(host);
        },
        policy: new ReconnectPolicy({ random: () => 0.5 })
      });
      controller.start();
      await delay(0);
      expect(controller.mode()).assertEqual('relay');
      expect(controller.state()).assertEqual('connected');
      expect(created.length).assertEqual(1);
      expect(created[0].sent.length).assertEqual(1);

      const first = JSON.parse(created[0].sent[0]) as Record<string, Object | null>;
      expect(first['method']).assertEqual('pairing.getEndpoints');
      const firstId = first['id'] as string;
      const firstParams = first['params'] as Record<string, Object | null>;
      const installReqId = firstParams['installReqId'] as string;
      expect(installReqId.indexOf('install-') === 0).assertTrue();
      created[0].events.onText('{"id":"' + firstId + '","ok":true,"result":{"v":1,"relay":' +
        ENDPOINT_JSON + ',"installStatus":{"v":1,"reqId":"' + installReqId + '","state":"not-found"}}}');
      await delay(0);

      expect(created[0].sent.length).assertEqual(2);
      const second = JSON.parse(created[0].sent[1]) as Record<string, Object | null>;
      expect(second['method']).assertEqual('pairing.provisionRelay');
      const secondId = second['id'] as string;
      const provisionParams = second['params'] as Record<string, Object | null>;
      expect(provisionParams['reqId']).assertEqual(installReqId);
      expect(provisionParams['newResumeTokenHash']).assertEqual(DETERMINISTIC_HASH);
      created[0].events.onText('{"id":"' + secondId + '","ok":true,"result":' +
        installedJson(installReqId) + '}');
      await delay(0);

      expect(created[0].sent.length).assertEqual(3);
      const third = JSON.parse(created[0].sent[2]) as Record<string, Object | null>;
      expect(third['method']).assertEqual('pairing.getEndpoints');
      const thirdId = third['id'] as string;
      created[0].events.onText('{"id":"' + thirdId + '","ok":true,"result":{"v":1,"relay":' +
        ENDPOINT_JSON + ',"installStatus":{"v":1,"reqId":"' + installReqId +
        '","state":"committed","result":' + installedJson(installReqId) + '}}}');
      await delay(0);

      expect(updates.length).assertEqual(1);
      expect(controller.relayBookkeepingError() === null).assertTrue();
      if (updates.length === 1 && updates[0].relayResume !== undefined) {
        const record = updates[0].relayResume as RelayResumeCredentialRecord;
        expect(record.token).assertEqual(DETERMINISTIC_TOKEN);
        expect(record.hash).assertEqual(DETERMINISTIC_HASH);
        expect(record.version).assertEqual(1);
      } else {
        expect(false).assertTrue();
      }
      controller.dispose();
    });

    it('session_controller_stops_retry_on_relay_credential_rejection', 0, async () => {
      const created: RejectingFakeConnection[] = [];
      let scheduledCount = 0;
      const scheduledCallbacks: (() => void)[] = [];
      const controller = new SessionController({
        host: relayHost(),
        createConnection: (): SupervisedConnection => {
          const conn = new RejectingFakeConnection();
          created.push(conn);
          return conn;
        },
        policy: new ReconnectPolicy({ random: () => 0.5 }),
        schedule: (callback: () => void, _delayMs: number): number => {
          scheduledCount += 1;
          scheduledCallbacks.push(callback);
          return scheduledCount;
        },
        cancelSchedule: (): void => {}
      });
      controller.start();
      await delay(0);
      await delay(0);
      expect(controller.state()).assertEqual('stopped');
      expect(controller.credentialWasRejected()).assertTrue();
      expect(created.length).assertEqual(1);
      const lastError = controller.lastError();
      expect(lastError !== null).assertTrue();
      if (lastError !== null) {
        expect(lastError.message).assertEqual('中继凭据被拒绝，请重新配对');
      }
      for (let i = 0; i < scheduledCallbacks.length; i++) {
        scheduledCallbacks[i]();
      }
      await delay(0);
      expect(created.length).assertEqual(1);
      expect(controller.state()).assertEqual('stopped');
      controller.dispose();
    });

    it('session_controller_stops_when_relay_has_no_usable_credential', 0, async () => {
      const host = relayHost();
      host.relayInvite = undefined;
      const controller = new SessionController({
        host: host,
        policy: new ReconnectPolicy({ random: () => 0.5 })
      });
      controller.start();
      await delay(0);
      await delay(0);
      expect(controller.state()).assertEqual('stopped');
      const lastError = controller.lastError();
      expect(lastError !== null).assertTrue();
      if (lastError !== null) {
        expect(lastError.message).assertEqual('没有可用的中继凭据，请重新配对');
      }
      controller.dispose();
    });

    it('describes_relay_outer_errors_and_rejection', 0, () => {
      const rejection = new RelayOuterError(4401, true, 'invalid invite', 'cell');
      expect(isRelayCredentialRejection(rejection)).assertTrue();
      expect(describeRelayError(rejection)).assertEqual('中继凭据被拒绝，请重新配对');
      const offline = new RelayOuterError(4404, false, 'host offline', 'cell');
      expect(isRelayCredentialRejection(offline)).assertFalse();
      expect(describeRelayError(offline)).assertEqual('桌面端离线，请确认电脑端应用已打开');
      const wrongCell = new RelayOuterError(4409, false, 'wrong cell', 'cell');
      expect(describeRelayError(wrongCell)).assertEqual('主机已迁移到其他中继节点，请重新配对');
      expect(describeRelayError(null) === null).assertTrue();
      expect(describeRelayError(new Error('plain')) === null).assertTrue();
    });
  });
}
