/**
 * 通知模型（notification models）：把 notifications.subscribe 的事件解析成本地通知要显示的标题与正文。
 * 事件形如 { type: 'notification', source, title, body, agentState?, notificationId?, worktreeId? }，
 * type 为 ready/end/dismiss 或其他时返回 null；标题正文缺省按零宽/空格清洗后截断到 80 与 180 字符。
 */

type JsonMap = Record<string, Object | null>;

export interface LocalNotificationContent {
  title: string;
  body: string;
  source: string;
  id: string;
}

function asJsonMap(value: Object | null | undefined): JsonMap | null {
  if (value === null || value === undefined || typeof value !== 'object' || Array.isArray(value)) {
    return null;
  }
  return value as JsonMap;
}

function clip(value: string, maxLength: number): string {
  const normalized = value.replace(/\s+/g, ' ').trim();
  if (normalized.length <= maxLength) {
    return normalized;
  }
  return normalized.substring(0, maxLength - 1) + '…';
}

/** 解析通知事件；不是通知类事件或缺少来源时返回 null。 */
export function parseNotificationEvent(event: Object | null): LocalNotificationContent | null {
  const map = asJsonMap(event);
  if (map === null) {
    return null;
  }
  if (map['type'] !== 'notification') {
    return null;
  }
  const sourceValue = map['source'];
  const source = typeof sourceValue === 'string' ? sourceValue as string : 'desktop';
  const titleValue = map['title'];
  const bodyValue = map['body'];
  const title = typeof titleValue === 'string' ? clip(titleValue as string, 80) : '';
  const body = typeof bodyValue === 'string' ? clip(bodyValue as string, 180) : '';
  if (title.length === 0 && body.length === 0) {
    return null;
  }
  const idValue = map['notificationId'];
  const notificationId = typeof idValue === 'string' ? idValue as string : '';
  return {
    title: title.length > 0 ? title : 'Orca',
    body: body,
    source: source,
    id: notificationId
  };
}
