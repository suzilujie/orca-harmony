/**
 * 自动任务（automation）只读模型：解析 automation.list 回包里的任务行与归属摘要，
 * 字段对齐共享契约与移动端 automation-reply-schema，缺字段用空值兜底、不因单行异常丢整表。
 */

export interface AutomationRow {
  id: string;
  name: string;
  prompt: string;
  agentId: string;
  enabled: boolean;
  rrule: string;
  timezone: string;
  nextRunAt: number;
  workspaceMode: string;
  lastRunStatus: string;
  lastRunAt: number;
  hasOwner: boolean;
}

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

function readBoolean(map: Record<string, Object | null>, key: string): boolean {
  return map[key] === true;
}

function readArray(map: Record<string, Object | null>, key: string): Object[] {
  const value = map[key];
  return Array.isArray(value) ? value as Object[] : [];
}

/** 解析 automation.list：按 id 把归属项（items）配到任务上；同一 id 出现多条归属则视为无归属 */
export function parseAutomationList(result: Object | null): AutomationRow[] {
  const root = asRecord(result);
  if (root === null) {
    return [];
  }
  const ownerByAutomation: Record<string, string[]> = {};
  const items = readArray(root, 'items');
  for (let i = 0; i < items.length; i++) {
    const item = asRecord(items[i]);
    if (item === null) {
      continue;
    }
    const automationId = readString(item, 'automationId');
    if (automationId.length === 0) {
      continue;
    }
    const summary = asRecord(item['usageSummary']);
    if (summary === null) {
      continue;
    }
    const encoded = readString(summary, 'lastRunStatus') + '\n' + readNumber(summary, 'lastRunAt').toString();
    if (ownerByAutomation[automationId] === undefined) {
      ownerByAutomation[automationId] = [encoded];
    } else {
      ownerByAutomation[automationId].push(encoded);
    }
  }
  const rows: AutomationRow[] = [];
  const automations = readArray(root, 'automations');
  for (let i = 0; i < automations.length; i++) {
    const automation = asRecord(automations[i]);
    if (automation === null) {
      continue;
    }
    const id = readString(automation, 'id');
    if (id.length === 0) {
      continue;
    }
    const owners = ownerByAutomation[id];
    const hasOwner = owners !== undefined && owners.length === 1;
    let lastRunStatus = '';
    let lastRunAt = 0;
    if (hasOwner) {
      const parts = owners[0].split('\n');
      lastRunStatus = parts.length > 0 ? parts[0] : '';
      lastRunAt = parts.length > 1 ? Number(parts[1]) : 0;
    }
    rows.push({
      id: id,
      name: readString(automation, 'name'),
      prompt: readString(automation, 'prompt'),
      agentId: readString(automation, 'agentId'),
      enabled: readBoolean(automation, 'enabled'),
      rrule: readString(automation, 'rrule'),
      timezone: readString(automation, 'timezone'),
      nextRunAt: readNumber(automation, 'nextRunAt'),
      workspaceMode: readString(automation, 'workspaceMode'),
      lastRunStatus: lastRunStatus,
      lastRunAt: lastRunAt,
      hasOwner: hasOwner
    });
  }
  return rows;
}

/** 毫秒时间戳转本地时区可读时间（UTC+8 由系统时区决定）；0 显示为短横线 */
export function formatLocalTime(ms: number): string {
  if (ms <= 0) {
    return '—';
  }
  const date = new Date(ms);
  const pad = (value: number): string => value < 10 ? '0' + value.toString() : value.toString();
  return date.getFullYear().toString() + '-' + pad(date.getMonth() + 1) + '-' + pad(date.getDate()) +
    ' ' + pad(date.getHours()) + ':' + pad(date.getMinutes());
}

/** 把 rrule 压成「每日 / 每周 / 每小时」一类短标签；认不出的保留原文前 24 字 */
export function describeSchedule(rrule: string): string {
  if (rrule.length === 0) {
    return '手动触发';
  }
  if (rrule.indexOf('FREQ=HOURLY') >= 0) {
    return '每小时';
  }
  if (rrule.indexOf('FREQ=DAILY') >= 0) {
    return '每天';
  }
  if (rrule.indexOf('FREQ=WEEKLY') >= 0) {
    return '每周';
  }
  if (rrule.indexOf('FREQ=MONTHLY') >= 0) {
    return '每月';
  }
  return rrule.length > 24 ? rrule.slice(0, 24) + '…' : rrule;
}
