/**
 * 跨端流转状态（handoff state）：把当前打开的会话打包进 want 参数，经应用接续（continuation）
 * 送到另一台设备；对端解码后在连上同一主机时直接回到该会话。只做编解码与校验，不碰系统接口。
 */

export interface HandoffState {
  worktree: string;
  sessionId: string;
  title: string;
  agent: string;
}

/** AppStorage 键：EntryAbility 收到流转参数后写入，Index 读取并清空。 */
export const HANDOFF_PENDING_KEY: string = 'handoffPending';

export const HANDOFF_PAGE_KEY: string = 'orca.handoff.page';
export const HANDOFF_WORKTREE_KEY: string = 'orca.handoff.worktree';
export const HANDOFF_SESSION_KEY: string = 'orca.handoff.sessionId';
export const HANDOFF_TITLE_KEY: string = 'orca.handoff.title';
export const HANDOFF_AGENT_KEY: string = 'orca.handoff.agent';
const HANDOFF_PAGE_VALUE: string = 'chat';

type ParamMap = Record<string, Object | null>;

function readString(map: ParamMap, key: string): string {
  const value = map[key];
  return typeof value === 'string' ? value as string : '';
}

/** 把会话写入 want 参数（source 端的 onContinue 调用）。 */
export function encodeHandoff(state: HandoffState, target: Record<string, Object>): void {
  target[HANDOFF_PAGE_KEY] = HANDOFF_PAGE_VALUE;
  target[HANDOFF_WORKTREE_KEY] = state.worktree;
  target[HANDOFF_SESSION_KEY] = state.sessionId;
  target[HANDOFF_TITLE_KEY] = state.title;
  target[HANDOFF_AGENT_KEY] = state.agent;
}

/** 从 want 参数解出会话；页面不对或会话必填字段缺失时返回 null。 */
export function decodeHandoff(params: ParamMap | undefined | null): HandoffState | null {
  if (params === undefined || params === null) {
    return null;
  }
  if (readString(params, HANDOFF_PAGE_KEY) !== HANDOFF_PAGE_VALUE) {
    return null;
  }
  const worktree = readString(params, HANDOFF_WORKTREE_KEY);
  const sessionId = readString(params, HANDOFF_SESSION_KEY);
  if (worktree.length === 0 || sessionId.length === 0) {
    return null;
  }
  return {
    worktree: worktree,
    sessionId: sessionId,
    title: readString(params, HANDOFF_TITLE_KEY),
    agent: readString(params, HANDOFF_AGENT_KEY)
  };
}

/** 序列化成紧凑 JSON，暂存到 AppStorage 交给 Index 读取。 */
export function encodeHandoffJson(state: HandoffState): string {
  return JSON.stringify(state);
}

/** 解析 AppStorage 里的流转 JSON；空串、坏 JSON、缺字段一律返回 null。 */
export function decodeHandoffJson(raw: string): HandoffState | null {
  if (raw.length === 0) {
    return null;
  }
  let parsed: Object | null = null;
  try {
    parsed = JSON.parse(raw) as Object | null;
  } catch (error) {
    return null;
  }
  if (parsed === null || typeof parsed !== 'object' || Array.isArray(parsed)) {
    return null;
  }
  const map = parsed as ParamMap;
  const worktree = readString(map, 'worktree');
  const sessionId = readString(map, 'sessionId');
  if (worktree.length === 0 || sessionId.length === 0) {
    return null;
  }
  return {
    worktree: worktree,
    sessionId: sessionId,
    title: readString(map, 'title'),
    agent: readString(map, 'agent')
  };
}
