import { describe, it, expect } from '@ohos/hypium';
import {
  canonicalJson,
  ChatRow,
  createOperationId,
  mergeRows,
  parseChatTabs,
  parseMutationResult,
  parseSubscribeEvent,
  payloadFingerprint,
  projectItem,
  sha256Hex,
  visibleRows
} from '../../../main/ets/common/agent/agent-session-protocol';

interface SendBodyFixture {
  kind: string;
  role: string;
  blocks: BlockFixture[];
}

interface BlockFixture {
  type: string;
  text: string;
}

interface SendFieldsFixture {
  body: SendBodyFixture;
}

interface ApprovalFieldsFixture {
  itemId: string;
  expectedRevision: number;
  optionId: string;
}

interface CanonicalFixture {
  z: number;
  a: string;
  m: boolean;
  list: number[];
  nested: NestedFixture;
}

interface NestedFixture {
  b: string;
  a: string;
}

interface TabFixture {
  type: string;
  id: string;
  title: string;
  sessionId: string;
  agent: string;
}

interface TabsResultFixture {
  tabs: TabFixture[];
}

interface ItemBodyFixture {
  kind: string;
  role: string;
  blocks: BlockFixture[];
}

interface ItemFixture {
  itemId: string;
  revision: number;
  body: Object;
}

interface OptionFixture {
  id: string;
  label: string;
  intent: string;
}

interface ResolutionFixture {
  state: string;
  selectedOptionId: string | null;
}

interface ApprovalBodyFixture {
  kind: string;
  title: string;
  toolName: string;
  description: string;
  options: OptionFixture[];
  resolution: ResolutionFixture;
}

interface PageFixture {
  items: Object[];
}

interface SnapshotFixture {
  type: string;
  sessionId: string;
  fence: string;
  page: PageFixture;
}

interface SubmissionsFixture {
  clientOperationId: string;
}

interface BatchBodyFixture {
  cursor: string;
  items: Object[];
  removedItemIds: string[];
  submissions: SubmissionsFixture[];
}

interface BatchEventFixture {
  type: string;
  fence: string;
  batch: BatchBodyFixture;
  page: PageFixture;
}

interface MutationResultFixture {
  ok: boolean;
  value: Object | null;
  refusal: Object | null;
}

interface ValueFixture {
  clientOperationId: string;
  fence: string;
}

interface RefusalFixture {
  code: string;
  message: string;
}

export default function agentSessionProtocolTest() {
  describe('AgentSessionProtocol', () => {
    it('canonical_json_sorts_keys_and_prints_arrays', 0, () => {
      const nested: NestedFixture = { b: 'two', a: 'one' };
      const value: CanonicalFixture = { z: 1, a: 'x', m: true, list: [3, 1], nested: nested };
      expect(canonicalJson(value)).assertEqual(
        '{"a":"x","list":[3,1],"m":true,"nested":{"a":"one","b":"two"},"z":1}');
      expect(canonicalJson(null)).assertEqual('null');
      expect(canonicalJson('a"b')).assertEqual('"a\\"b"');
    });

    it('sha256_matches_known_vector', 0, () => {
      expect(sha256Hex('abc')).assertEqual(
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
      expect(sha256Hex('')).assertEqual(
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855');
    });

    it('payload_fingerprint_matches_reference_vectors', 0, () => {
      const block: BlockFixture = { type: 'text', text: 'hi' };
      const body: SendBodyFixture = { kind: 'message', role: 'user', blocks: [block] };
      const sendFields: SendFieldsFixture = { body: body };
      expect(payloadFingerprint('agentSession.send', 's1', sendFields)).assertEqual(
        'cb444eff2ae3eacf6af762bce389426e3052dd4a8d9e993ca4665d26c20ec132');
      const approvalFields: ApprovalFieldsFixture = {
        itemId: 'it1',
        expectedRevision: 2,
        optionId: 'allow_once'
      };
      expect(payloadFingerprint('agentSession.respondToApproval', 's1', approvalFields)).assertEqual(
        'e43badb3ff9a0717d17b5c54f04d48f31b6bf24d9491e1dc64884f771eff6f8e');
    });

    it('operation_id_keeps_only_hex_digits', 0, () => {
      expect(createOperationId('00ab-cdef-1234', 1700000000000)).assertEqual('1700000000000-00abcdef1234');
    });

    it('parses_only_agent_session_tabs', 0, () => {
      const chat: TabFixture = { type: 'agent-session', id: 't1', title: '修 bug', sessionId: 's1', agent: 'claude' };
      const term: TabFixture = { type: 'terminal', id: 't2', title: '', sessionId: '', agent: '' };
      const result: TabsResultFixture = { tabs: [chat, term] };
      const rows = parseChatTabs(result);
      expect(rows.length).assertEqual(1);
      expect(rows[0].sessionId).assertEqual('s1');
      expect(rows[0].title).assertEqual('修 bug');
      expect(rows[0].agent).assertEqual('claude');
    });

    it('projects_message_and_pending_approval', 0, () => {
      const block: BlockFixture = { type: 'text', text: 'hello' };
      const body: ItemBodyFixture = { kind: 'message', role: 'user', blocks: [block] };
      const item: ItemFixture = { itemId: 'i1', revision: 1, body: body };
      const row = projectItem(item);
      expect(row !== null).assertTrue();
      if (row !== null) {
        expect(row.kind).assertEqual('user');
        expect(row.text).assertEqual('hello');
      }
      const allow: OptionFixture = { id: 'allow_once', label: '允许一次', intent: 'allow' };
      const deny: OptionFixture = { id: 'reject_once', label: '拒绝', intent: 'reject' };
      const resolution: ResolutionFixture = { state: 'pending', selectedOptionId: null };
      const approval: ApprovalBodyFixture = {
        kind: 'approval',
        title: '执行命令',
        toolName: 'bash',
        description: 'rm -rf build',
        options: [allow, deny],
        resolution: resolution
      };
      const approvalItem: ItemFixture = { itemId: 'i2', revision: 3, body: approval };
      const approvalRow = projectItem(approvalItem);
      expect(approvalRow !== null).assertTrue();
      if (approvalRow !== null) {
        expect(approvalRow.kind).assertEqual('approval');
        expect(approvalRow.pendingPrompt).assertTrue();
        expect(approvalRow.revision).assertEqual(3);
        expect(approvalRow.options.length).assertEqual(2);
        expect(approvalRow.options[0].id).assertEqual('allow_once');
        expect(approvalRow.text).assertEqual('bash：执行命令\nrm -rf build');
      }
    });

    it('snapshot_then_batch_merges_and_removes', 0, () => {
      const block: BlockFixture = { type: 'text', text: 'hi' };
      const body: ItemBodyFixture = { kind: 'message', role: 'assistant', blocks: [block] };
      const first: ItemFixture = { itemId: 'i1', revision: 1, body: body };
      const page: PageFixture = { items: [first] };
      const snapshot: SnapshotFixture = { type: 'snapshot', sessionId: 's1', fence: 'f1', page: page };
      const snap = parseSubscribeEvent(snapshot);
      expect(snap.kind).assertEqual('snapshot');
      expect(snap.fence).assertEqual('f1');
      expect(snap.rows.length).assertEqual(1);

      const submission: SubmissionsFixture = { clientOperationId: 'op1' };
      const batchBody: BatchBodyFixture = {
        cursor: 'c2',
        items: [first],
        removedItemIds: [],
        submissions: [submission]
      };
      const emptyPage: PageFixture = { items: [] };
      const batchEvent: BatchEventFixture = { type: 'batch', fence: 'f2', batch: batchBody, page: emptyPage };
      const batch = parseSubscribeEvent(batchEvent);
      expect(batch.kind).assertEqual('batch');
      expect(batch.fence).assertEqual('f2');
      expect(batch.settledOperationIds[0]).assertEqual('op1');
      const merged = mergeRows(snap.rows, batch.rows, batch.removedIds);
      expect(merged.length).assertEqual(1);
      const updated: ItemFixture = { itemId: 'i1', revision: 2, body: body };
      const second = projectItem(updated);
      expect(second !== null).assertTrue();
      if (second !== null) {
        const replaced = mergeRows(merged, [second], []);
        expect(replaced.length).assertEqual(1);
        expect(replaced[0].revision).assertEqual(2);
        const emptied = mergeRows(replaced, [], ['i1']);
        expect(emptied.length).assertEqual(0);
      }
    });

    it('mutation_result_reads_refusal_and_value', 0, () => {
      const okValue: ValueFixture = { clientOperationId: 'op1', fence: 'f9' };
      const okResult: MutationResultFixture = { ok: true, value: okValue, refusal: null };
      const ok = parseMutationResult(okResult);
      expect(ok.ok).assertTrue();
      expect(ok.settledOperationId).assertEqual('op1');
      expect(ok.fence).assertEqual('f9');
      const refusal: RefusalFixture = { code: 'stale_fence', message: '栅栏过期' };
      const badResult: MutationResultFixture = { ok: false, value: null, refusal: refusal };
      const bad = parseMutationResult(badResult);
      expect(bad.ok).assertFalse();
      expect(bad.refusalCode).assertEqual('stale_fence');
      expect(bad.refusalMessage).assertEqual('栅栏过期');
      const empty = parseMutationResult(null);
      expect(empty.ok).assertFalse();
      expect(empty.refusalCode).assertEqual('empty');
    });

    it('hides_empty_status_rows', 0, () => {
      const body: ItemBodyFixture = { kind: 'status', role: '', blocks: [] };
      const item: ItemFixture = { itemId: 'i9', revision: 1, body: body };
      const row = projectItem(item);
      expect(row !== null).assertTrue();
      if (row !== null) {
        const rows: ChatRow[] = [row];
        expect(visibleRows(rows).length).assertEqual(0);
      }
    });
  });
}
