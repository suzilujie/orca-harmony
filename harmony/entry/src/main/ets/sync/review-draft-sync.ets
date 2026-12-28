/**
 * 评审草稿多端同步（distributedDataObject）：手机与平板连到同一 orca 主机时，
 * 用同一条会话 ID 同步「当前选中行 + 已标注行 + 批注」的序列化草稿，任一端改动实时推到另一端。
 * 分布式对象创建或入网失败（无权限、未组网）时静默降级为本地草稿，不影响标注功能。
 */

import { distributedDataObject } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';

/** 分布式对象里承载草稿 JSON 的字段对象。 */
interface DraftSource {
  draft: string;
}

/** DataObject 加上草稿字段后的类型，便于直接读写 draft。 */
interface DraftDataObject extends distributedDataObject.DataObject {
  draft: string;
}

/** 由工作区与文件路径算稳定会话 ID：同文件在两端得到相同 sessionId，仅字母数字下划线。 */
export function reviewSessionId(worktree: string, filePath: string): string {
  const seed = worktree + '|' + filePath;
  let hash = 2166136261;
  for (let i = 0; i < seed.length; i++) {
    hash = (hash ^ seed.charCodeAt(i)) >>> 0;
    hash = Math.imul(hash, 16777619) >>> 0;
  }
  return 'orca_review_' + hash.toString(16);
}

export class ReviewDraftSync {
  private object: DraftDataObject | null = null;
  private onRemote: (raw: string) => void = (_raw: string): void => {};

  private readonly onChange: (sessionId: string, fields: string[]) => void =
    (_sessionId: string, fields: string[]): void => {
      if (fields.indexOf('draft') < 0) {
        return;
      }
      const object = this.object;
      if (object === null) {
        return;
      }
      this.onRemote(object.draft);
    };

  /** 加入同步会话并订阅远端改动；成功返回 true，失败返回 false（降级本地）。 */
  bind(context: common.UIAbilityContext, sessionId: string, initial: string,
    onRemote: (raw: string) => void): boolean {
    this.unbind();
    this.onRemote = onRemote;
    try {
      const source: DraftSource = { draft: initial };
      const created = distributedDataObject.create(context, source) as DraftDataObject;
      created.on('change', this.onChange);
      created.setSessionId(sessionId).then((): void => {}, (_error: Object): void => {});
      this.object = created;
      return true;
    } catch (error) {
      this.object = null;
      return false;
    }
  }

  /** 本地草稿变化后推给对端。 */
  publish(raw: string): void {
    const object = this.object;
    if (object === null) {
      return;
    }
    try {
      object.draft = raw;
    } catch (error) {
    }
  }

  /** 离开同步会话。 */
  unbind(): void {
    const object = this.object;
    this.object = null;
    if (object === null) {
      return;
    }
    try {
      object.off('change', this.onChange);
      object.setSessionId('').then((): void => {}, (_error: Object): void => {});
    } catch (error) {
    }
  }
}
