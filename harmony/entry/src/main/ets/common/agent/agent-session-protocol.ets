/**
 * 结构化智能体会话（structured agent session）的最小客户端协议工具：
 * 规范化 JSON、负载指纹（payload fingerprint）、变更信封（mutation envelope），
 * 以及订阅快照 / 批次事件与条目的投影。只做客户端渲染需要的那部分字段，不重写完整状态机。
 */

import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { encodeUtf8 } from '../e2ee/e2ee-codec';

export interface MutationEnvelope {
  sessionId: string;
  clientOperationId: string;
  expectedRuntimeFence: string | null;
  payloadFingerprint: string;
}

export interface ChatTabRow {
  tabId: string;
  sessionId: string;
  title: string;
  agent: string;
}

export interface PromptOptionRow {
  id: string;
  label: string;
  description: string;
  intent: string;
}

export type ChatRowKind =
  'user' | 'assistant' | 'reasoning' | 'tool' | 'approval' | 'question' | 'turn' | 'status' | 'other';

export interface ChatRow {
  itemId: string;
  kind: ChatRowKind;
  text: string;
  revision: number;
  resolved: boolean;
  resolutionLabel: string;
  selectedOptionId: string;
  options: PromptOptionRow[];
  /** 审批/提问是否还等着用户回答 */
  pendingPrompt: boolean;
  turnId: string;
}

export type SubscribeEventKind = 'snapshot' | 'batch' | 'reset' | 'end' | 'error' | 'other';

export interface SubscribeEvent {
  kind: SubscribeEventKind;
  fence: string | null;
  rows: ChatRow[];
  removedIds: string[];
  settledOperationIds: string[];
  message: string;
}

export interface MutationResult {
  ok: boolean;
  refusalCode: string;
  refusalMessage: string;
  settledOperationId: string;
  fence: string | null;
}

interface FingerprintPayload {
  method: string;
  sessionId: string;
  fields: Object;
}

export interface EnvelopeParams {
  envelope: MutationEnvelope;
}

/** 规范化 JSON：对象按键名升序、丢弃 undefined，数组保持顺序，语义与参考实现一致。 */
export function canonicalJson(value: Object | null): string {
  if (value === null || typeof value === 'undefined') {
    return 'null';
  }
  if (Array.isArray(value)) {
    const items: string[] = [];
    const array = value as Object[];
    for (let i = 0; i < array.length; i++) {
      items.push(canonicalJson(array[i]));
    }
    return '[' + items.join(',') + ']';
  }
  if (typeof value === 'string' || typeof value === 'number' || typeof value === 'boolean') {
    return JSON.stringify(value);
  }
  const record = value as Record<string, Object | null>;
  const keys = Object.keys(record).sort();
  const parts: string[] = [];
  for (let i = 0; i < keys.length; i++) {
    const key = keys[i];
    const entry = record[key];
    if (typeof entry === 'undefined') {
      continue;
    }
    parts.push(JSON.stringify(key) + ':' + canonicalJson(entry));
  }
  return '{' + parts.join(',') + '}';
}

/** SHA-256 十六进制小写摘要 */
export function sha256Hex(text: string): string {
  const md = cryptoFramework.createMd('SHA256');
  if (text.length > 0) {
    const input: cryptoFramework.DataBlob = { data: encodeUtf8(text) };
    md.updateSync(input);
  }
  const digest = md.digestSync();
  let out = '';
  for (let i = 0; i < digest.data.length; i++) {
    out += digest.data[i].toString(16).padStart(2, '0');
  }
  return out;
}

/** 一次变更的操作 id：毫秒时间戳 + 随机 UUID 的十六进制数字 */
export function createOperationId(uuidHex: string, nowMs: number): string {
  let digits = '';
  for (let i = 0; i < uuidHex.length; i++) {
    const ch = uuidHex[i];
    if ((ch >= '0' && ch <= '9') || (ch >= 'a' && ch <= 'f')) {
      digits += ch;
    }
  }
  return nowMs.toString() + '-' + digits.slice(0, 32);
}

export function payloadFingerprint(method: string, sessionId: string, fields: Object): string {
  const payload: FingerprintPayload = {
    method: method,
    sessionId: sessionId,
    fields: fields
  };
  return sha256Hex(canonicalJson(payload));
}

export function buildEnvelope(sessionId: string, method: string, fields: Object,
  fence: string | null, uuidHex: string, nowMs: number): MutationEnvelope {
  const envelope: MutationEnvelope = {
    sessionId: sessionId,
    clientOperationId: createOperationId(uuidHex, nowMs),
    expectedRuntimeFence: fence,
    payloadFingerprint: payloadFingerprint(method, sessionId, fields)
  };
  return envelope;
}

function recordOf(value: Object | null): Record<string, Object | null> | null {
  if (value === null || typeof value !== 'object' || Array.isArray(value)) {
    return null;
  }
  return value as Record<string, Object | null>;
}

function stringField(record: Record<string, Object | null> | null, key: string): string {
  if (record === null) {
    return '';
  }
  const value = record[key];
  if (typeof value === 'string') {
    return value;
  }
  return '';
}

function numberField(record: Record<string, Object | null> | null, key: string): number {
  if (record === null) {
    return 0;
  }
  const value = record[key];
  if (typeof value === 'number') {
    return value;
  }
  return 0;
}

function arrayField(record: Record<string, Object | null> | null, key: string): Object[] {
  if (record === null) {
    return [];
  }
  const value = record[key];
  if (Array.isArray(value)) {
    return value as Object[];
  }
  return [];
}

/** 读取会话标签列表，只保留可打开的智能体会话标签 */
export function parseChatTabs(result: Object | null): ChatTabRow[] {
  const root = recordOf(result);
  const tabs = arrayField(root, 'tabs');
  const rows: ChatTabRow[] = [];
  for (let i = 0; i < tabs.length; i++) {
    const tab = recordOf(tabs[i]);
    if (tab === null) {
      continue;
    }
    if (stringField(tab, 'type') !== 'agent-session') {
      continue;
    }
    const sessionId = stringField(tab, 'sessionId');
    if (sessionId.length === 0) {
      continue;
    }
    rows.push({
      tabId: stringField(tab, 'id'),
      sessionId: sessionId,
      title: stringField(tab, 'title'),
      agent: stringField(tab, 'agent')
    });
  }
  return rows;
}

function blocksText(blocks: Object[]): string {
  const parts: string[] = [];
  for (let i = 0; i < blocks.length; i++) {
    const block = recordOf(blocks[i]);
    if (block === null) {
      continue;
    }
    const type = stringField(block, 'type');
    const text = stringField(block, 'text');
    if (text.length > 0) {
      parts.push(text);
    } else if (type.length > 0) {
      const name = stringField(block, 'name');
      parts.push('[' + type + (name.length > 0 ? ' ' + name : '') + ']');
    }
  }
  return parts.join('\n');
}

function parseOptions(raw: Object[]): PromptOptionRow[] {
  const options: PromptOptionRow[] = [];
  for (let i = 0; i < raw.length; i++) {
    const option = recordOf(raw[i]);
    if (option === null) {
      continue;
    }
    const id = stringField(option, 'id');
    if (id.length === 0) {
      continue;
    }
    options.push({
      id: id,
      label: stringField(option, 'label'),
      description: stringField(option, 'description'),
      intent: stringField(option, 'intent')
    });
  }
  return options;
}

/** 把一条协议条目投影成聊天行；未知类型折叠为 other，不参与交互 */
export function projectItem(raw: Object): ChatRow | null {
  const item = recordOf(raw);
  if (item === null) {
    return null;
  }
  const itemId = stringField(item, 'itemId');
  const body = recordOf(item['body']);
  if (itemId.length === 0 || body === null) {
    return null;
  }
  const kind = stringField(body, 'kind');
  const revision = numberField(item, 'revision');
  const turnId = stringField(body, 'turnId');
  if (kind === 'message') {
    const role = stringField(body, 'role');
    return {
      itemId: itemId,
      kind: role === 'user' ? 'user' : 'assistant',
      text: blocksText(arrayField(body, 'blocks')),
      revision: revision,
      resolved: false,
      resolutionLabel: '',
      selectedOptionId: '',
      options: [],
      pendingPrompt: false,
      turnId: turnId
    };
  }
  if (kind === 'reasoning') {
    const blocks = arrayField(body, 'blocks');
    const summary = stringField(body, 'summary');
    const text = blocks.length > 0 ? blocksText(blocks) : summary;
    return simpleRow(itemId, 'reasoning', text, revision);
  }
  if (kind === 'toolCall') {
    const name = stringField(body, 'name');
    const tool = stringField(body, 'toolName');
    const label = name.length > 0 ? name : tool;
    const status = stringField(body, 'status');
    const detail = stringField(body, 'summary');
    const text = (label.length > 0 ? label : 'tool') + (status.length > 0 ? ' · ' + status : '') +
      (detail.length > 0 ? '\n' + detail : '');
    return simpleRow(itemId, 'tool', text, revision);
  }
  if (kind === 'approval') {
    const resolution = recordOf(body['resolution']);
    const state = stringField(resolution, 'state');
    const title = stringField(body, 'title');
    const description = stringField(body, 'description');
    const toolName = stringField(body, 'toolName');
    const text = (toolName.length > 0 ? toolName + '：' : '') + title + (description.length > 0 ? '\n' + description : '');
    return {
      itemId: itemId,
      kind: 'approval',
      text: text,
      revision: revision,
      resolved: state !== 'pending',
      resolutionLabel: resolutionLabel(state, stringField(resolution, 'selectedOptionId')),
      selectedOptionId: stringField(resolution, 'selectedOptionId'),
      options: parseOptions(arrayField(body, 'options')),
      pendingPrompt: state === 'pending',
      turnId: turnId
    };
  }
  if (kind === 'question') {
    const resolution = recordOf(body['resolution']);
    const state = stringField(resolution, 'state');
    return {
      itemId: itemId,
      kind: 'question',
      text: stringField(body, 'question'),
      revision: revision,
      resolved: state !== 'pending',
      resolutionLabel: resolutionLabel(state, stringField(resolution, 'selectedOptionId')),
      selectedOptionId: stringField(resolution, 'selectedOptionId'),
      options: parseOptions(arrayField(body, 'options')),
      pendingPrompt: state === 'pending',
      turnId: turnId
    };
  }
  if (kind === 'turn') {
    const state = stringField(body, 'state');
    return simpleRow(itemId, 'turn', state.length > 0 ? '回合 · ' + state : '回合', revision);
  }
  if (kind === 'status') {
    const text = stringField(body, 'text');
    return simpleRow(itemId, 'status', text, revision);
  }
  return simpleRow(itemId, 'other', kind, revision);
}

function simpleRow(itemId: string, kind: ChatRowKind, text: string, revision: number): ChatRow {
  return {
    itemId: itemId,
    kind: kind,
    text: text,
    revision: revision,
    resolved: false,
    resolutionLabel: '',
    selectedOptionId: '',
    options: [],
    pendingPrompt: false,
    turnId: ''
  };
}

function resolutionLabel(state: string, selectedOptionId: string): string {
  if (state === 'pending') {
    return '等待回答';
  }
  if (state === 'cancelled') {
    return '已取消';
  }
  if (selectedOptionId.length > 0) {
    return '已选 ' + selectedOptionId;
  }
  return state.length > 0 ? '已处理（' + state + '）' : '已处理';
}

function parseRows(raw: Object[]): ChatRow[] {
  const rows: ChatRow[] = [];
  for (let i = 0; i < raw.length; i++) {
    const row = projectItem(raw[i]);
    if (row !== null) {
      rows.push(row);
    }
  }
  return rows;
}

/** 解析订阅事件：快照给全量、批次给增量、重置要求整页替换、结束给收尾原因 */
export function parseSubscribeEvent(raw: Object | null): SubscribeEvent {
  const event = recordOf(raw);
  if (event === null) {
    return {
      kind: 'other',
      fence: null,
      rows: [],
      removedIds: [],
      settledOperationIds: [],
      message: ''
    };
  }
  const kind = stringField(event, 'type');
  const fence = stringField(event, 'fence');
  const fenceValue = fence.length > 0 ? fence : null;
  if (kind === 'snapshot') {
    const page = recordOf(event['page']);
    return {
      kind: 'snapshot',
      fence: fenceValue,
      rows: parseRows(arrayField(page, 'items')),
      removedIds: [],
      settledOperationIds: [],
      message: ''
    };
  }
  if (kind === 'reset') {
    const page = recordOf(event['page']);
    return {
      kind: 'reset',
      fence: fenceValue,
      rows: parseRows(arrayField(page, 'items')),
      removedIds: [],
      settledOperationIds: [],
      message: stringField(event, 'reason')
    };
  }
  if (kind === 'batch') {
    const batch = recordOf(event['batch']);
    const page = recordOf(event['page']);
    const items = arrayField(batch, 'items').length > 0 ? arrayField(batch, 'items') : arrayField(page, 'items');
    const removed: string[] = [];
    const removedRaw = arrayField(batch, 'removedItemIds');
    for (let i = 0; i < removedRaw.length; i++) {
      const id = removedRaw[i];
      if (typeof id === 'string') {
        removed.push(id);
      }
    }
    const settled: string[] = [];
    const submissions = arrayField(batch, 'submissions');
    for (let i = 0; i < submissions.length; i++) {
      const submission = recordOf(submissions[i]);
      const operationId = stringField(submission, 'clientOperationId');
      if (operationId.length > 0) {
        settled.push(operationId);
      }
    }
    return {
      kind: 'batch',
      fence: fenceValue,
      rows: parseRows(items),
      removedIds: removed,
      settledOperationIds: settled,
      message: ''
    };
  }
  if (kind === 'end') {
    return {
      kind: 'end',
      fence: null,
      rows: [],
      removedIds: [],
      settledOperationIds: [],
      message: stringField(event, 'reason')
    };
  }
  if (kind === 'error') {
    const error = recordOf(event['error']);
    return {
      kind: 'error',
      fence: null,
      rows: [],
      removedIds: [],
      settledOperationIds: [],
      message: stringField(error, 'message')
    };
  }
  return {
    kind: 'other',
    fence: fenceValue,
    rows: [],
    removedIds: [],
    settledOperationIds: [],
    message: ''
  };
}

/** 解析变更返回：成功带 value，失败带 refusal */
export function parseMutationResult(raw: Object | null): MutationResult {
  const result = recordOf(raw);
  if (result === null) {
    return {
      ok: false,
      refusalCode: 'empty',
      refusalMessage: '主机没有返回结果',
      settledOperationId: '',
      fence: null
    };
  }
  const ok = result['ok'] === true;
  const refusal = recordOf(result['refusal']);
  const value = recordOf(result['value']);
  const settledOperationId = stringField(value, 'clientOperationId');
  const fence = stringField(value, 'fence');
  const code = stringField(refusal, 'code');
  const message = stringField(refusal, 'message');
  return {
    ok: ok,
    refusalCode: code,
    refusalMessage: message.length > 0 ? message : (ok ? '' : '主机拒绝了这次操作（' + code + '）'),
    settledOperationId: settledOperationId,
    fence: fence.length > 0 ? fence : null
  };
}

/** 条目按 id 覆盖、按出现顺序保留；移除项先删掉，新项一律排到末尾 */
export function mergeRows(existing: ChatRow[], upserts: ChatRow[], removedIds: string[]): ChatRow[] {
  let rows: ChatRow[] = existing.slice();
  for (let i = 0; i < removedIds.length; i++) {
    const id = removedIds[i];
    rows = rows.filter((row: ChatRow): boolean => row.itemId !== id);
  }
  for (let i = 0; i < upserts.length; i++) {
    const incoming = upserts[i];
    let replaced = false;
    for (let j = 0; j < rows.length; j++) {
      if (rows[j].itemId === incoming.itemId) {
        rows[j] = incoming;
        replaced = true;
        break;
      }
    }
    if (!replaced) {
      rows.push(incoming);
    }
  }
  return rows;
}

/** 只显示文本行：把空文本的 typing/状态类条目过滤掉 */
export function visibleRows(rows: ChatRow[]): ChatRow[] {
  const visible: ChatRow[] = [];
  for (let i = 0; i < rows.length; i++) {
    const row = rows[i];
    if (row.kind === 'status' && row.text.length === 0) {
      continue;
    }
    visible.push(row);
  }
  return visible;
}
