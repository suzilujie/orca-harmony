/**
 * 服务卡片桥接（service form bridge）：把主应用算出来的概览文案写进偏好存储，
 * 并推给所有已添加的卡片（formProvider.updateForm）；卡片方 EntryFormAbility 负责登记 / 注销 formId。
 */

import { common } from '@kit.AbilityKit';
import { formBindingData, formProvider } from '@kit.FormKit';
import { PreferencesBackend } from '../store/preferences-backend';

const STORE_NAME = 'orca_forms';
const SUMMARY_KEY = 'summary';
const IDS_KEY = 'form_ids';

interface FormCardData {
  summary: string;
}

function backend(context: common.Context): PreferencesBackend {
  return new PreferencesBackend(context, STORE_NAME);
}

export function readFormSummary(context: common.Context): string {
  const value = backend(context).get(SUMMARY_KEY);
  return value !== null ? value : '未连接主机';
}

export function readFormIds(context: common.Context): string[] {
  const raw = backend(context).get(IDS_KEY);
  if (raw === null) {
    return [];
  }
  try {
    const parsed = JSON.parse(raw) as Object;
    if (!Array.isArray(parsed)) {
      return [];
    }
    const list = parsed as Object[];
    const ids: string[] = [];
    for (let i = 0; i < list.length; i++) {
      if (typeof list[i] === 'string') {
        ids.push(list[i] as string);
      }
    }
    return ids;
  } catch (error) {
    return [];
  }
}

export function rememberFormId(context: common.Context, formId: string): void {
  const ids = readFormIds(context);
  if (ids.indexOf(formId) >= 0) {
    return;
  }
  ids.push(formId);
  backend(context).set(IDS_KEY, JSON.stringify(ids));
}

export function forgetFormId(context: common.Context, formId: string): void {
  const ids = readFormIds(context);
  const kept: string[] = [];
  for (let i = 0; i < ids.length; i++) {
    if (ids[i] !== formId) {
      kept.push(ids[i]);
    }
  }
  backend(context).set(IDS_KEY, JSON.stringify(kept));
}

/** 更新概览文案并刷新所有已登记卡片；无卡片时只落盘。 */
export async function publishFormSummary(context: common.Context, summary: string): Promise<void> {
  backend(context).set(SUMMARY_KEY, summary);
  const ids = readFormIds(context);
  for (let i = 0; i < ids.length; i++) {
    const data: FormCardData = { summary: summary };
    try {
      await formProvider.updateForm(ids[i], formBindingData.createFormBindingData(data));
    } catch (error) {
    }
  }
}
