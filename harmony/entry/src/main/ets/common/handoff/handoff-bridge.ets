/**
 * 跨端流转桥接（handoff bridge）：Index 在打开、恢复或清除会话时记录当前可流转的会话，
 * EntryAbility.onContinue 读取后打包进 want 参数。模块级单例，不依赖系统接口，便于测试。
 */

import { HandoffState } from './handoff-state';

let current: HandoffState | null = null;

export function setCurrentHandoff(state: HandoffState | null): void {
  current = state;
}

export function getCurrentHandoff(): HandoffState | null {
  return current;
}
