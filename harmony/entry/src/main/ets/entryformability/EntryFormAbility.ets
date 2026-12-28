/**
 * 服务卡片扩展能力（form extension ability）：卡片添加时登记 formId 并回传最近一次概览文案，
 * 移除时注销；卡片定时刷新时重读同一份概览文案。
 */

import { FormExtensionAbility, formBindingData, formProvider } from '@kit.FormKit';
import { Want } from '@kit.AbilityKit';
import {
  forgetFormId,
  readFormSummary,
  rememberFormId
} from '../common/glance/form-bridge';

const FORM_ID_KEY = 'ohos.extra.param.key.form_identity';

interface FormCardData {
  summary: string;
}

export default class EntryFormAbility extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    const formId = want.parameters !== undefined && want.parameters[FORM_ID_KEY] !== undefined
      ? want.parameters[FORM_ID_KEY] as string : '';
    const summary = readFormSummary(this.context);
    if (formId.length > 0) {
      rememberFormId(this.context, formId);
    }
    const data: FormCardData = { summary: summary };
    return formBindingData.createFormBindingData(data);
  }

  onUpdateForm(formId: string): void {
    const summary = readFormSummary(this.context);
    const data: FormCardData = { summary: summary };
    formProvider.updateForm(formId, formBindingData.createFormBindingData(data)).catch((error: Object): void => {
      return;
    });
  }

  onRemoveForm(formId: string): void {
    forgetFormId(this.context, formId);
  }
}
