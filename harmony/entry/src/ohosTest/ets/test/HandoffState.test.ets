import { describe, it, expect } from '@ohos/hypium';
import {
  decodeHandoff,
  decodeHandoffJson,
  encodeHandoff,
  encodeHandoffJson,
  HANDOFF_AGENT_KEY,
  HANDOFF_PAGE_KEY,
  HANDOFF_SESSION_KEY,
  HANDOFF_TITLE_KEY,
  HANDOFF_WORKTREE_KEY,
  HandoffState
} from '../../../main/ets/common/handoff/handoff-state';

function sampleState(): HandoffState {
  return {
    worktree: 'a9348f36-cdac-4934-8cfd-711ff9c0c461',
    sessionId: 'ca0d75a7-3f8f-488d-a861-cdfa18495714',
    title: 'Update mobile',
    agent: 'dsh'
  };
}

export default function handoffStateTest() {
  describe('HandoffState', () => {
    it('encodes_into_want_params_and_decodes_back', 0, () => {
      const params: Record<string, Object> = {};
      encodeHandoff(sampleState(), params);
      expect(params[HANDOFF_PAGE_KEY]).assertEqual('chat');
      expect(params[HANDOFF_WORKTREE_KEY]).assertEqual('a9348f36-cdac-4934-8cfd-711ff9c0c461');
      const decoded = decodeHandoff(params);
      expect(decoded !== null).assertTrue();
      if (decoded !== null) {
        expect(decoded.worktree).assertEqual('a9348f36-cdac-4934-8cfd-711ff9c0c461');
        expect(decoded.sessionId).assertEqual('ca0d75a7-3f8f-488d-a861-cdfa18495714');
        expect(decoded.title).assertEqual('Update mobile');
        expect(decoded.agent).assertEqual('dsh');
      }
    });

    it('rejects_missing_or_unknown_params', 0, () => {
      expect(decodeHandoff(undefined) === null).assertTrue();
      expect(decodeHandoff(null) === null).assertTrue();
      const noPage: Record<string, Object> = {
        'orca.handoff.worktree': 'wt',
        'orca.handoff.sessionId': 's1'
      };
      expect(decodeHandoff(noPage) === null).assertTrue();
      const wrongPage: Record<string, Object> = {
        'orca.handoff.page': 'settings',
        'orca.handoff.worktree': 'wt',
        'orca.handoff.sessionId': 's1'
      };
      expect(decodeHandoff(wrongPage) === null).assertTrue();
      const noSession: Record<string, Object> = {
        'orca.handoff.page': 'chat',
        'orca.handoff.worktree': 'wt'
      };
      expect(decodeHandoff(noSession) === null).assertTrue();
    });

    it('tolerates_empty_title_and_agent', 0, () => {
      const params: Record<string, Object> = {
        'orca.handoff.page': 'chat',
        'orca.handoff.worktree': 'wt',
        'orca.handoff.sessionId': 's1'
      };
      const decoded = decodeHandoff(params);
      expect(decoded !== null).assertTrue();
      if (decoded !== null) {
        expect(decoded.title).assertEqual('');
        expect(decoded.agent).assertEqual('');
      }
      expect(params[HANDOFF_TITLE_KEY] === undefined).assertTrue();
      expect(params[HANDOFF_AGENT_KEY] === undefined).assertTrue();
      expect(params[HANDOFF_SESSION_KEY]).assertEqual('s1');
    });

    it('round_trips_json_and_rejects_corrupt_json', 0, () => {
      const raw = encodeHandoffJson(sampleState());
      const decoded = decodeHandoffJson(raw);
      expect(decoded !== null).assertTrue();
      if (decoded !== null) {
        expect(decoded.sessionId).assertEqual('ca0d75a7-3f8f-488d-a861-cdfa18495714');
        expect(decoded.agent).assertEqual('dsh');
      }
      expect(decodeHandoffJson('') === null).assertTrue();
      expect(decodeHandoffJson('{not json') === null).assertTrue();
      expect(decodeHandoffJson('[]') === null).assertTrue();
      expect(decodeHandoffJson('{"worktree":"wt"}') === null).assertTrue();
      expect(decodeHandoffJson('{"worktree":"wt","sessionId":"s1"}') !== null).assertTrue();
    });
  });
}
