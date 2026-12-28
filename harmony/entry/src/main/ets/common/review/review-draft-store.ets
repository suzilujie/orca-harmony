/**
 * 评审草稿本地存储（review draft local store）：基于 preferences 保存最近一份序列化草稿，
 * 重启应用后仍能恢复当前文件的标注与批注；只存一份，切文件时按 filePath 校验是否采用。
 */

import { common } from '@kit.AbilityKit';
import { PreferencesBackend } from '../store/preferences-backend';

const STORE_NAME = 'orca_review_draft';
const DRAFT_KEY = 'review_draft';

export class ReviewDraftStore {
  private readonly backend: PreferencesBackend;

  constructor(context: common.Context) {
    this.backend = new PreferencesBackend(context, STORE_NAME);
  }

  load(): string {
    const value = this.backend.get(DRAFT_KEY);
    return value !== null ? value : '';
  }

  save(payload: string): void {
    if (payload.length === 0) {
      this.backend.remove(DRAFT_KEY);
      return;
    }
    this.backend.set(DRAFT_KEY, payload);
  }
}
