import { describe, it, expect } from '@ohos/hypium';
import { MemoryKeyValueBackend } from '../../../main/ets/common/store/kv-backend';
import { PairedHost, PairingStore } from '../../../main/ets/common/store/pairing-store';
import {
  PairedHost as HostAlias
} from '../../../main/ets/common/store/pairing-store';

function sampleHost(): PairedHost {
  return {
    endpoint: 'ws://192.168.1.20:6769',
    deviceToken: 'token-abc',
    hostPublicKeyB64: 'D6poTtKIZ7l/Smot7l34zpdOdrcBjj8iocTPJnhXDyA=',
    pairedDeviceId: 'dev-1',
    savedAt: 1798376772000
  };
}

export default function pairingStoreTest() {
  describe('PairingStore', () => {
    it('saves_and_loads_paired_host', 0, () => {
      const store = new PairingStore(new MemoryKeyValueBackend());
      expect(store.load() === null).assertTrue();
      store.save(sampleHost());
      const loaded = store.load();
      expect(loaded !== null).assertTrue();
      if (loaded !== null) {
        expect(loaded.endpoint).assertEqual('ws://192.168.1.20:6769');
        expect(loaded.deviceToken).assertEqual('token-abc');
        expect(loaded.hostPublicKeyB64).assertEqual('D6poTtKIZ7l/Smot7l34zpdOdrcBjj8iocTPJnhXDyA=');
        expect(loaded.pairedDeviceId).assertEqual('dev-1');
        expect(loaded.savedAt).assertEqual(1798376772000);
      }
    });

    it('allows_empty_paired_device_id_and_clears', 0, () => {
      const store = new PairingStore(new MemoryKeyValueBackend());
      const host: HostAlias = sampleHost();
      host.pairedDeviceId = '';
      store.save(host);
      const loaded = store.load();
      expect(loaded !== null).assertTrue();
      if (loaded !== null) {
        expect(loaded.pairedDeviceId).assertEqual('');
      }
      store.clear();
      expect(store.load() === null).assertTrue();
    });

    it('rejects_corrupt_or_incomplete_records', 0, () => {
      const backend = new MemoryKeyValueBackend();
      const store = new PairingStore(backend, 'k');
      backend.set('k', '{not json');
      expect(store.load() === null).assertTrue();
      backend.set('k', '{"endpoint":"ws://x","deviceToken":"t"}');
      expect(store.load() === null).assertTrue();
      backend.set('k', '[]');
      expect(store.load() === null).assertTrue();
      backend.set('k', '{"endpoint":"ws://x","deviceToken":"t","hostPublicKeyB64":"pk","savedAt":"bad"}');
      const loaded = store.load();
      expect(loaded !== null).assertTrue();
      if (loaded !== null) {
        expect(loaded.savedAt).assertEqual(0);
        expect(loaded.relay === undefined).assertTrue();
      }
    });

    it('round_trips_relay_endpoint_and_resume_without_persisting_invite', 0, () => {
      const backend = new MemoryKeyValueBackend();
      const store = new PairingStore(backend);
      const host = sampleHost();
      host.relay = {
        relayHostId: 'AbCdEfGhIjKlMnOp',
        cellUrl: 'https://cell.example.com',
        directorUrl: 'https://director.example.com',
        assignmentEpoch: 7
      };
      host.relayInvite = { token: 'invite-token', expiresAt: 1800000000000 };
      host.relayResume = {
        token: 'resume-token',
        hash: 'resume-hash',
        version: 2,
        expiresAt: 1900000000000
      };
      store.save(host);
      const raw = backend.get('paired-host-v1');
      expect(raw !== null).assertTrue();
      if (raw !== null) {
        expect(raw.indexOf('relayInvite') < 0).assertTrue();
        expect(raw.indexOf('invite-token') < 0).assertTrue();
      }
      const loaded = store.load();
      expect(loaded !== null).assertTrue();
      if (loaded !== null) {
        expect(loaded.relayInvite === undefined).assertTrue();
        expect(loaded.relay !== undefined).assertTrue();
        expect(loaded.relayResume !== undefined).assertTrue();
        if (loaded.relay !== undefined && loaded.relayResume !== undefined) {
          expect(loaded.relay.relayHostId).assertEqual('AbCdEfGhIjKlMnOp');
          expect(loaded.relay.cellUrl).assertEqual('https://cell.example.com');
          expect(loaded.relay.assignmentEpoch).assertEqual(7);
          expect(loaded.relayResume.token).assertEqual('resume-token');
          expect(loaded.relayResume.version).assertEqual(2);
          expect(loaded.relayResume.expiresAt).assertEqual(1900000000000);
        }
      }
    });

    it('drops_invalid_relay_fields_but_keeps_direct_host', 0, () => {
      const backend = new MemoryKeyValueBackend();
      const store = new PairingStore(backend, 'k');
      backend.set('k', '{"endpoint":"ws://x","deviceToken":"t","hostPublicKeyB64":"pk",' +
        '"relay":{"relayHostId":"h","cellUrl":"c"},"relayResume":{"token":"tk"}}');
      const loaded = store.load();
      expect(loaded !== null).assertTrue();
      if (loaded !== null) {
        expect(loaded.relay === undefined).assertTrue();
        expect(loaded.relayResume === undefined).assertTrue();
      }
      backend.set('k', '{"endpoint":"ws://x","deviceToken":"t","hostPublicKeyB64":"pk",' +
        '"relay":{"relayHostId":"h","cellUrl":"c","directorUrl":"d","assignmentEpoch":3},' +
        '"relayResume":{"token":"tk","hash":"hs"}}');
      const partial = store.load();
      expect(partial !== null).assertTrue();
      if (partial !== null) {
        expect(partial.relay !== undefined).assertTrue();
        expect(partial.relayResume === undefined).assertTrue();
      }
    });
  });
}
