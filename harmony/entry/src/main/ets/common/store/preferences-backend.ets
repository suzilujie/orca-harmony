/**
 * preferences 后端的键值存储（preferences key-value backend）：把 KeyValueBackend 落到应用的 preferences 存储。
 * 同步读写，空字符串视为未设置；每次写后立即 flush，保证进程被杀后配对信息不丢。
 */

import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { KeyValueBackend } from './kv-backend';

const STORE_NAME = 'orca_harmony_store';

export class PreferencesBackend implements KeyValueBackend {
  private readonly store: preferences.Preferences;

  constructor(context: common.Context, name?: string) {
    const storeName = name !== undefined ? name : STORE_NAME;
    this.store = preferences.getPreferencesSync(context, { name: storeName });
  }

  get(key: string): string | null {
    const value = this.store.getSync(key, '');
    if (typeof value !== 'string' || value.length === 0) {
      return null;
    }
    return value;
  }

  set(key: string, value: string): void {
    this.store.putSync(key, value);
    this.store.flush();
  }

  remove(key: string): void {
    this.store.deleteSync(key);
    this.store.flush();
  }
}
