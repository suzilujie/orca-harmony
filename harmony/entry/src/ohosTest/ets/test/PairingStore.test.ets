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
      }
    });
  });
}
