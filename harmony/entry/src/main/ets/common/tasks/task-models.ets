/**
 * 任务板模型（task board models）：把 GitHub 工作项、Linear 议题、Jira 议题三种回包
 * 归一成统一的 TaskItemRow（编号 + 标题 + 副标题）。字段缺失或结构不符时跳过该行，不丢整页。
 */

export interface TaskItemRow {
  id: string;
  title: string;
  subtitle: string;
}

export type TaskSourceKey = 'github' | 'linear' | 'jira';

interface TaskSourceDef {
  key: TaskSourceKey;
  label: string;
}

export const TASK_SOURCES: TaskSourceDef[] = [
  { key: 'github', label: 'GitHub' },
  { key: 'linear', label: 'Linear' },
  { key: 'jira', label: 'Jira' }
];

function asRecord(value: Object | null): Record<string, Object | null> | null {
  if (value === null || typeof value !== 'object' || Array.isArray(value)) {
    return null;
  }
  return value as Record<string, Object | null>;
}

function readString(map: Record<string, Object | null>, key: string): string {
  const value = map[key];
  return typeof value === 'string' ? value : '';
}

function readNumber(map: Record<string, Object | null>, key: string): number {
  const value = map[key];
  return typeof value === 'number' ? value : 0;
}

/** 从数组、{items}、{issues} 三种信封里取出条目数组。 */
function extractItems(result: Object | null, envelopeKeys: string[]): Object[] {
  if (result === null) {
    return [];
  }
  if (Array.isArray(result)) {
    return result as Object[];
  }
  const root = asRecord(result);
  if (root === null) {
    return [];
  }
  for (let i = 0; i < envelopeKeys.length; i++) {
    const value = root[envelopeKeys[i]];
    if (Array.isArray(value)) {
      return value as Object[];
    }
  }
  return [];
}

/** GitHub 工作项（issue / pr）：类型 + 编号作 ID，状态与标签做副标题。 */
export function parseGitHubWorkItems(result: Object | null): TaskItemRow[] {
  const items = extractItems(result, ['items']);
  const rows: TaskItemRow[] = [];
  for (let i = 0; i < items.length; i++) {
    const map = asRecord(items[i]);
    if (map === null) {
      continue;
    }
    const number = readNumber(map, 'number');
    const type = readString(map, 'type');
    const title = readString(map, 'title');
    if (number <= 0 || title.length === 0) {
      continue;
    }
    const prefix = type === 'pr' ? 'PR' : 'Issue';
    const state = readString(map, 'state');
    const labels: string[] = [];
    const rawLabels = map['labels'];
    if (Array.isArray(rawLabels)) {
      const list = rawLabels as Object[];
      for (let j = 0; j < list.length; j++) {
        if (typeof list[j] === 'string') {
          labels.push(list[j] as string);
        }
      }
    }
    let subtitle = prefix + ' #' + number.toString();
    if (state.length > 0) {
      subtitle += ' · ' + state;
    }
    if (labels.length > 0) {
      subtitle += ' · ' + labels.join(', ');
    }
    rows.push({ id: type + ':' + number.toString(), title: title, subtitle: subtitle });
  }
  return rows;
}

/** Linear 议题：identifier 作 ID，状态名做副标题。 */
export function parseLinearIssues(result: Object | null): TaskItemRow[] {
  const items = extractItems(result, ['items', 'issues']);
  const rows: TaskItemRow[] = [];
  for (let i = 0; i < items.length; i++) {
    const map = asRecord(items[i]);
    if (map === null) {
      continue;
    }
    const identifier = readString(map, 'identifier');
    const title = readString(map, 'title');
    if (identifier.length === 0 || title.length === 0) {
      continue;
    }
    const stateMap = asRecord(map['state']);
    const state = stateMap !== null ? readString(stateMap, 'name') : '';
    const subtitle = state.length > 0 ? identifier + ' · ' + state : identifier;
    rows.push({ id: identifier, title: title, subtitle: subtitle });
  }
  return rows;
}

/** Jira 议题：key 作 ID，status.name 做副标题。 */
export function parseJiraIssues(result: Object | null): TaskItemRow[] {
  const items = extractItems(result, ['items', 'issues']);
  const rows: TaskItemRow[] = [];
  for (let i = 0; i < items.length; i++) {
    const map = asRecord(items[i]);
    if (map === null) {
      continue;
    }
    const key = readString(map, 'key');
    const title = readString(map, 'title');
    if (key.length === 0 || title.length === 0) {
      continue;
    }
    const statusMap = asRecord(map['status']);
    const status = statusMap !== null ? readString(statusMap, 'name') : '';
    const subtitle = status.length > 0 ? key + ' · ' + status : key;
    rows.push({ id: key, title: title, subtitle: subtitle });
  }
  return rows;
}
