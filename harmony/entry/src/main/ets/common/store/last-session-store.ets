/**
 * 上次会话记录（last session store）：保存最近打开的智能体会话（工作区、会话 ID、标题、智能体），
 * 供下次启动连上主机后恢复到聊天页。数据以 JSON 字符串放在键值后端；
 * 读取时校验必填字段，缺失或格式非法一律视为没有记录。
 */

import { KeyValueBackend } from './kv-backend';

export interface LastSession {
  worktree: string;
  sessionId: string;
  title: string;
  agent: string;
  savedAt: number;
}

const DEFAULT_KEY = 'last-session-v1';

type JsonMap = Record<string, Object | null>;

function asJsonMap(value: Object | null): JsonMap | null {
  if (value === null || typeof value !== 'object' || Array.isArray(value)) {
    return null;
  }
  return value as JsonMap;
}

function readNonEmptyString(map: JsonMap, key: string): string | null {
  const value = map[key];
  return typeof value === 'string' && (value as string).length > 0 ? value as string : null;
}

function readString(map: JsonMap, key: string): string {
  const value = map[key];
  return typeof value === 'string' ? value as string : '';
}

export class LastSessionStore {
  private readonly backend: KeyValueBackend;
  private readonly key: string;

  constructor(backend: KeyValueBackend, key?: string) {
    this.backend = backend;
    this.key = key !== undefined ? key : DEFAULT_KEY;
  }

  load(): LastSession | null {
    const raw = this.backend.get(this.key);
    if (raw === null) {
      return null;
    }
    let parsed: Object | null = null;
    try {
      parsed = JSON.parse(raw) as Object | null;
    } catch (error) {
      return null;
    }
    const map = asJsonMap(parsed);
    if (map === null) {
      return null;
    }
    const worktree = readNonEmptyString(map, 'worktree');
    const sessionId = readNonEmptyString(map, 'sessionId');
    if (worktree === null || sessionId === null) {
      return null;
    }
    const savedAtValue = map['savedAt'];
    const savedAt = typeof savedAtValue === 'number' && Number.isFinite(savedAtValue as number)
      ? savedAtValue as number
      : 0;
    return {
      worktree: worktree,
      sessionId: sessionId,
      title: readString(map, 'title'),
      agent: readString(map, 'agent'),
      savedAt: savedAt
    };
  }

  save(session: LastSession): void {
    const record: LastSession = {
      worktree: session.worktree,
      sessionId: session.sessionId,
      title: session.title,
      agent: session.agent,
      savedAt: session.savedAt
    };
    this.backend.set(this.key, JSON.stringify(record));
  }

  clear(): void {
    this.backend.remove(this.key);
  }
}
