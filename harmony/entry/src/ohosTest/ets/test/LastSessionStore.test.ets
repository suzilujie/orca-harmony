import { describe, it, expect } from '@ohos/hypium';
import { MemoryKeyValueBackend } from '../../../main/ets/common/store/kv-backend';
import { LastSession, LastSessionStore } from '../../../main/ets/common/store/last-session-store';

function sampleSession(): LastSession {
  return {
    worktree: 'a9348f36-4171-472e-8af0-334e05638221',
    sessionId: 'session-1',
    title: 'Update mobile',
    agent: 'dsh',
    savedAt: 1798429021406
  };
}

export default function lastSessionStoreTest() {
  describe('LastSessionStore', () => {
    it('saves_and_loads_last_session', 0, () => {
      const store = new LastSessionStore(new MemoryKeyValueBackend());
      expect(store.load() === null).assertTrue();
      store.save(sampleSession());
      const loaded = store.load();
      expect(loaded !== null).assertTrue();
      if (loaded !== null) {
        expect(loaded.worktree).assertEqual('a9348f36-4171-472e-8af0-334e05638221');
        expect(loaded.sessionId).assertEqual('session-1');
        expect(loaded.title).assertEqual('Update mobile');
        expect(loaded.agent).assertEqual('dsh');
        expect(loaded.savedAt).assertEqual(1798429021406);
      }
    });

    it('allows_empty_title_and_agent_and_clears', 0, () => {
      const store = new LastSessionStore(new MemoryKeyValueBackend());
      const session = sampleSession();
      session.title = '';
      session.agent = '';
      store.save(session);
      const loaded = store.load();
      expect(loaded !== null).assertTrue();
      if (loaded !== null) {
        expect(loaded.title).assertEqual('');
        expect(loaded.agent).assertEqual('');
      }
      store.clear();
      expect(store.load() === null).assertTrue();
    });

    it('rejects_corrupt_or_incomplete_records', 0, () => {
      const backend = new MemoryKeyValueBackend();
      const store = new LastSessionStore(backend, 'k');
      backend.set('k', '{not json');
      expect(store.load() === null).assertTrue();
      backend.set('k', '[]');
      expect(store.load() === null).assertTrue();
      backend.set('k', '{"sessionId":"s1"}');
      expect(store.load() === null).assertTrue();
      backend.set('k', '{"worktree":"wt"}');
      expect(store.load() === null).assertTrue();
      backend.set('k', '{"worktree":"wt","sessionId":"s1","title":1,"agent":null,"savedAt":"bad"}');
      const loaded = store.load();
      expect(loaded !== null).assertTrue();
      if (loaded !== null) {
        expect(loaded.title).assertEqual('');
        expect(loaded.agent).assertEqual('');
        expect(loaded.savedAt).assertEqual(0);
      }
    });

    it('keeps_last_saved_session_on_overwrite', 0, () => {
      const store = new LastSessionStore(new MemoryKeyValueBackend());
      store.save(sampleSession());
      const next = sampleSession();
      next.sessionId = 'session-2';
      next.title = 'Fix diff overflow';
      next.agent = 'claude';
      next.savedAt = 1798429100000;
      store.save(next);
      const loaded = store.load();
      expect(loaded !== null).assertTrue();
      if (loaded !== null) {
        expect(loaded.sessionId).assertEqual('session-2');
        expect(loaded.title).assertEqual('Fix diff overflow');
        expect(loaded.agent).assertEqual('claude');
        expect(loaded.savedAt).assertEqual(1798429100000);
      }
    });
  });
}
