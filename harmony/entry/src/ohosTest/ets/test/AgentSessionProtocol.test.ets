import { describe, it, expect } from '@ohos/hypium';
import {
  canonicalJson,
  ChatRow,
  createOperationId,
  latestTurnState,
  mergeRows,
  parseChatTabs,
  parseContinueResult,
  parseMutationResult,
  parseSubscribeEvent,
  payloadFingerprint,
  projectItem,
  sha256Hex,
  visibleRows
} from '../../../main/ets/common/agent/agent-session-protocol';
import {
  AGENT_SESSION_PENDING_SEND_RESULT_CAPABILITY,
  AGENT_SESSION_TURN_ITEM_CAPABILITY,
  STRUCTURED_AGENT_SESSION_CAPABILITY,
  agentSessionClientCapabilities
} from '../../../main/ets/common/agent/agent-session-capabilities';
import {
  describeAgentSessionError,
  describeContinueOutcome
} from '../../../main/ets/common/agent/agent-session-error-text';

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
  role?: string;
  blocks?: BlockFixture[];
  state?: string;
  text?: string;
}

interface MessageStateBodyFixture {
  kind: string;
  role: string;
  blocks: BlockFixture[];
  state: string;
}

interface ToolInputFixture {
  file_path: string;
}

interface ToolCallBodyFixture {
  kind: string;
  name: string;
  state: string;
  input: ToolInputFixture;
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

interface QuestionFieldFixture {
  id: string;
  question: string;
  multiSelect: boolean;
  options: OptionFixture[];
}

interface QuestionBodyFixture {
  kind: string;
  question: string;
  options: OptionFixture[];
  questions: QuestionFieldFixture[];
  resolution: ResolutionFixture;
}

interface PageFixture {
  items: Object[];
}

interface SnapshotFixture {
  type: string;
  sessionId: string;
  fence: number;
  page: PageFixture;
}

interface BatchBodyFixture {
  cursor: string;
  items: Object[];
  removedItemIds: string[];
}

interface BatchEventFixture {
  type: string;
  fence?: number;
  batch: BatchBodyFixture;
}

interface MutationResultFixture {
  ok: boolean;
  replayed?: boolean;
  fence?: number;
  cursor?: string;
  value?: Object | null;
  refusal?: RefusalFixture | null;
}

interface SendValueFixture {
  clientMessageId: string;
  submission: string;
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
      const resolved: ResolutionFixture = { state: 'resolved', selectedOptionId: 'allow_once' };
      const resolvedApproval: ApprovalBodyFixture = {
        kind: 'approval',
        title: '执行命令',
        toolName: 'bash',
        description: '',
        options: [allow, deny],
        resolution: resolved
      };
      const resolvedItem: ItemFixture = { itemId: 'i2', revision: 4, body: resolvedApproval };
      const resolvedRow = projectItem(resolvedItem);
      expect(resolvedRow !== null).assertTrue();
      if (resolvedRow !== null) {
        expect(resolvedRow.resolved).assertTrue();
        expect(resolvedRow.resolutionLabel).assertEqual('已选 允许一次');
      }
    });

    it('projects_question_options_from_questions_and_keeps_latest_turn_only', 0, () => {
      const questionOptions: OptionFixture[] = [
        { id: 'q1', label: '方案 A', intent: '' },
        { id: 'q2', label: '方案 B', intent: '' }
      ];
      const questionFields: QuestionFieldFixture[] = [
        { id: 'field1', question: '选哪个？', multiSelect: false, options: questionOptions }
      ];
      const pending: ResolutionFixture = { state: 'pending', selectedOptionId: null };
      const single: QuestionBodyFixture = {
        kind: 'question',
        question: '选哪个？',
        options: [],
        questions: questionFields,
        resolution: pending
      };
      const singleItem: ItemFixture = { itemId: 'q1', revision: 2, body: single };
      const singleRow = projectItem(singleItem);
      expect(singleRow !== null).assertTrue();
      if (singleRow !== null) {
        expect(singleRow.kind).assertEqual('question');
        expect(singleRow.options.length).assertEqual(2);
        expect(singleRow.options[0].label).assertEqual('方案 A');
      }
      const answered: ResolutionFixture = { state: 'resolved', selectedOptionId: 'q1' };
      const answeredBody: QuestionBodyFixture = {
        kind: 'question',
        question: '选哪个？',
        options: [],
        questions: [questionFields[0], questionFields[0]],
        resolution: answered
      };
      const answeredItem: ItemFixture = { itemId: 'q2', revision: 3, body: answeredBody };
      const answeredRow = projectItem(answeredItem);
      expect(answeredRow !== null).assertTrue();
      if (answeredRow !== null) {
        expect(answeredRow.options.length).assertEqual(0);
        expect(answeredRow.resolutionLabel).assertEqual('已选 方案 A');
      }

      const interruptedBody: ItemBodyFixture = { kind: 'turn', state: 'interrupted' };
      const completedBody: ItemBodyFixture = { kind: 'turn', state: 'completed' };
      const interruptedItem: ItemFixture = { itemId: 't1', revision: 5, body: interruptedBody };
      const completedItem: ItemFixture = { itemId: 't2', revision: 6, body: completedBody };
      const interruptedRow = projectItem(interruptedItem);
      const completedRow = projectItem(completedItem);
      expect(interruptedRow !== null && completedRow !== null).assertTrue();
      if (interruptedRow !== null && completedRow !== null) {
        const oldCutOnly: ChatRow[] = [interruptedRow, completedRow];
        expect(visibleRows(oldCutOnly).length).assertEqual(0);
        expect(visibleRows([completedRow, interruptedRow]).length).assertEqual(1);
      }

      const continued = parseContinueResult(JSON.parse(
        '{"sessionId":"s1","outcome":"refused","reason":"not_interrupted"}') as Object);
      expect(continued.outcome).assertEqual('refused');
      expect(continued.reason).assertEqual('not_interrupted');
      expect(describeContinueOutcome('continued', '')).assertEqual('');
      expect(describeContinueOutcome('pending', '')).assertEqual('');
      expect(describeContinueOutcome('superseded', '')).assertEqual('');
      expect(describeContinueOutcome('refused', 'not_interrupted')).assertEqual('无法继续该回合：not_interrupted');
      expect(describeContinueOutcome('refused', '')).assertEqual('主机拒绝继续该回合');
      expect(describeContinueOutcome('unknown', '')).assertEqual('继续回合结果未知，请稍后查看会话状态');
    });

    it('snapshot_then_batch_merges_and_removes', 0, () => {
      const block: BlockFixture = { type: 'text', text: 'hi' };
      const body: ItemBodyFixture = { kind: 'message', role: 'assistant', blocks: [block] };
      const first: ItemFixture = { itemId: 'i1', revision: 1, body: body };
      const page: PageFixture = { items: [first] };
      const snapshot: SnapshotFixture = { type: 'snapshot', sessionId: 's1', fence: 3, page: page };
      const snap = parseSubscribeEvent(snapshot);
      expect(snap.kind).assertEqual('snapshot');
      expect(snap.fence).assertEqual(3);
      expect(snap.rows.length).assertEqual(1);

      const batchBody: BatchBodyFixture = {
        cursor: 'c2',
        items: [first],
        removedItemIds: []
      };
      const batchEvent: BatchEventFixture = { type: 'batch', fence: 4, batch: batchBody };
      const batch = parseSubscribeEvent(batchEvent);
      expect(batch.kind).assertEqual('batch');
      expect(batch.fence).assertEqual(4);
      const batchWithoutFence: BatchEventFixture = { type: 'batch', batch: batchBody };
      expect(parseSubscribeEvent(batchWithoutFence).fence === null).assertTrue();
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

    it('mutation_result_reads_refusal_and_top_level_fence', 0, () => {
      const okValue: SendValueFixture = { clientMessageId: 'm1', submission: 'pending' };
      const okResult: MutationResultFixture = {
        ok: true,
        replayed: false,
        fence: 9,
        cursor: 'c1',
        value: okValue
      };
      const ok = parseMutationResult(okResult);
      expect(ok.ok).assertTrue();
      expect(ok.fence).assertEqual(9);
      expect(ok.refusalMessage).assertEqual('');
      const refusal: RefusalFixture = { code: 'stale_fence', message: '栅栏过期' };
      const badResult: MutationResultFixture = { ok: false, refusal: refusal };
      const bad = parseMutationResult(badResult);
      expect(bad.ok).assertFalse();
      expect(bad.refusalCode).assertEqual('stale_fence');
      expect(bad.refusalMessage).assertEqual('栅栏过期');
      expect(bad.fence === null).assertTrue();
      const empty = parseMutationResult(null);
      expect(empty.ok).assertFalse();
      expect(empty.refusalCode).assertEqual('empty');
    });

    it('projects_reasoning_tool_and_filters_turn_rows', 0, () => {
      const reasoningBlock: BlockFixture = { type: 'text', text: '先想一想' };
      const reasoningBody: MessageStateBodyFixture = {
        kind: 'message',
        role: 'reasoning',
        blocks: [reasoningBlock],
        state: 'completed'
      };
      const reasoningItem: ItemFixture = { itemId: 'r1', revision: 2, body: reasoningBody };
      const reasoning = projectItem(reasoningItem);
      expect(reasoning !== null).assertTrue();
      if (reasoning !== null) {
        expect(reasoning.kind).assertEqual('reasoning');
        expect(reasoning.state).assertEqual('completed');
        expect(reasoning.text).assertEqual('先想一想');
      }

      const input: ToolInputFixture = { file_path: 'README.md' };
      const toolBody: ToolCallBodyFixture = {
        kind: 'tool-call',
        name: 'read',
        state: 'completed',
        input: input
      };
      const toolItem: ItemFixture = { itemId: 't1', revision: 2, body: toolBody };
      const toolRow = projectItem(toolItem);
      expect(toolRow !== null).assertTrue();
      if (toolRow !== null) {
        expect(toolRow.kind).assertEqual('tool');
        expect(toolRow.state).assertEqual('completed');
        expect(toolRow.text).assertEqual('read · 已完成\nREADME.md');
      }

      const doneBody: ItemBodyFixture = { kind: 'turn', state: 'completed' };
      const runningBody: ItemBodyFixture = { kind: 'turn', state: 'running' };
      const interruptedBody: ItemBodyFixture = { kind: 'turn', state: 'interrupted' };
      const doneItem: ItemFixture = { itemId: 'u1', revision: 4, body: doneBody };
      const runningItem: ItemFixture = { itemId: 'u2', revision: 4, body: runningBody };
      const interruptedItem: ItemFixture = { itemId: 'u3', revision: 4, body: interruptedBody };
      const doneRow = projectItem(doneItem);
      const runningRow = projectItem(runningItem);
      const interruptedRow = projectItem(interruptedItem);
      expect(doneRow !== null && runningRow !== null && interruptedRow !== null).assertTrue();
      if (doneRow !== null && runningRow !== null && interruptedRow !== null) {
        expect(doneRow.text).assertEqual('已完成');
        expect(interruptedRow.text).assertEqual('回合已中断');
        const rows: ChatRow[] = [doneRow, interruptedRow];
        const visible = visibleRows(rows);
        expect(visible.length).assertEqual(1);
        expect(visible[0].kind).assertEqual('turn');
        expect(visible[0].state).assertEqual('interrupted');
        expect(latestTurnState(rows)).assertEqual('interrupted');
        const runningRows: ChatRow[] = [doneRow, runningRow];
        expect(latestTurnState(runningRows)).assertEqual('running');
        expect(visibleRows(runningRows).length).assertEqual(0);
      }
    });

    it('hides_empty_status_rows', 0, () => {
      const body: ItemBodyFixture = { kind: 'status', text: '' };
      const item: ItemFixture = { itemId: 'i9', revision: 1, body: body };
      const row = projectItem(item);
      expect(row !== null).assertTrue();
      if (row !== null) {
        const rows: ChatRow[] = [row];
        expect(visibleRows(rows).length).assertEqual(0);
      }
    });

    it('declares_structured_session_capabilities', 0, () => {
      expect(STRUCTURED_AGENT_SESSION_CAPABILITY).assertEqual('agent-session.structured.v1');
      expect(AGENT_SESSION_TURN_ITEM_CAPABILITY).assertEqual('agent-session.turn-item.v1');
      expect(AGENT_SESSION_PENDING_SEND_RESULT_CAPABILITY).assertEqual('agent-session.pending-send-result.v1');
      const capabilities = agentSessionClientCapabilities();
      expect(capabilities.length).assertEqual(3);
      expect(capabilities.indexOf(STRUCTURED_AGENT_SESSION_CAPABILITY) >= 0).assertTrue();
      expect(capabilities.indexOf(AGENT_SESSION_TURN_ITEM_CAPABILITY) >= 0).assertTrue();
      expect(capabilities.indexOf(AGENT_SESSION_PENDING_SEND_RESULT_CAPABILITY) >= 0).assertTrue();
    });

    it('describes_structured_session_errors_by_refusal_reason', 0, () => {
      const raw = '会话订阅出错：runtime_error: structured_agent_session_unsupported';
      expect(describeAgentSessionError(raw, 'structured_agent_session_unsupported', 'clientCapabilityMissing'))
        .assertEqual('手机端缺少主机要求的结构化会话能力，请更新应用后重试');
      expect(describeAgentSessionError(raw, 'structured_agent_session_unsupported', 'hostDisabled'))
        .assertEqual('电脑端未启用结构化会话，无法打开这个会话');
      expect(describeAgentSessionError(raw, 'structured_agent_session_unsupported', 'hostUnsupported'))
        .assertEqual('电脑端不支持这个智能体的结构化会话，请更新桌面端');
      expect(describeAgentSessionError(raw, 'structured_agent_session_unsupported', ''))
        .assertEqual('这个会话暂时无法在手机端打开结构化对话，请到电脑上查看');
      expect(describeAgentSessionError(raw, '', ''))
        .assertEqual('这个会话暂时无法在手机端打开结构化对话，请到电脑上查看');
      expect(describeAgentSessionError('socket closed', '', '')).assertEqual('socket closed');
    });
  });
}
