/**
 * 自动任务页（automations page）：展示主机上归属当前设备的自动任务（automation.list），
 * 支持启用 / 停用（automation.update 的 enabled 字段）与立即运行（automation.runNow），
 * 显示名称、启用状态、触发节奏、下次运行时间与最近一次运行状态。视觉同其他分组列表页。
 */

import { SessionController } from '../common/session/session-controller';
import {
  AutomationRow,
  describeSchedule,
  formatLocalTime,
  parseAutomationList
} from '../common/automation/automation-models';
import { MobileColor, MobileRadii, MobileSpacing, MobileType } from '../common/ui/mobile-theme';
import { CONTENT_MAX_WIDTH } from '../common/ui/breakpoints';

interface AutomationListParams {
  selector?: Object;
}

interface AutomationUpdateFields {
  enabled: boolean;
}

interface AutomationUpdateParams {
  id: string;
  updates: AutomationUpdateFields;
}

interface AutomationRunNowParams {
  id: string;
}

interface AutomationEnabledResponse {
  automation: Object;
}

@Component
export struct AutomationsPage {
  controller: SessionController | null = null;
  onBack: () => void = () => {};
  @State private rows: AutomationRow[] = [];
  @State private message: string = '正在加载…';
  @State private notice: string = '';
  @State private busyId: string = '';

  aboutToAppear(): void {
    this.refresh();
  }

  private refresh(): void {
    const controller = this.controller;
    if (controller === null) {
      this.message = '未连接';
      return;
    }
    this.message = '正在加载…';
    const params: AutomationListParams = {};
    controller.rpc.request('automation.list', params).then((result: Object | null): void => {
      const rows = parseAutomationList(result);
      this.rows = rows;
      this.message = rows.length === 0 ? '还没有归属这台设备的自动任务' : '';
    }, (error: Object): void => {
      this.message = '加载自动任务失败：' + (error as Error).message;
    });
  }

  /** 启用 / 停用（automation.update 只提交 enabled 补丁，宿主按补丁语义保留其余字段）。 */
  private setEnabled(row: AutomationRow, next: boolean): void {
    const controller = this.controller;
    if (controller === null || this.busyId.length > 0) {
      return;
    }
    this.busyId = row.id;
    this.notice = '';
    const params: AutomationUpdateParams = { id: row.id, updates: { enabled: next } };
    controller.rpc.request('automation.update', params).then((_result: Object | null): void => {
      this.busyId = '';
      this.notice = (next ? '已启用：' : '已停用：') + (row.name.length > 0 ? row.name : row.id);
      this.refresh();
    }, (error: Object): void => {
      this.busyId = '';
      this.notice = (next ? '启用失败：' : '停用失败：') + (error as Error).message;
    });
  }

  /** 立即运行一次（automation.runNow），结果由宿主排队执行，列表稍后刷新。 */
  private runNow(row: AutomationRow): void {
    const controller = this.controller;
    if (controller === null || this.busyId.length > 0) {
      return;
    }
    this.busyId = row.id;
    this.notice = '';
    const params: AutomationRunNowParams = { id: row.id };
    controller.rpc.request('automation.runNow', params).then((_result: Object | null): void => {
      this.busyId = '';
      this.notice = '已排队运行：' + (row.name.length > 0 ? row.name : row.id);
      this.refresh();
    }, (error: Object): void => {
      this.busyId = '';
      this.notice = '运行失败：' + (error as Error).message;
    });
  }

  private subtitle(row: AutomationRow): string {
    const schedule = describeSchedule(row.rrule);
    const next = row.enabled && row.nextRunAt > 0 ? ' · 下次 ' + formatLocalTime(row.nextRunAt) : '';
    const agent = row.agentId.length > 0 ? row.agentId + ' · ' : '';
    return agent + schedule + next;
  }

  private lastRunText(row: AutomationRow): string {
    if (!row.hasOwner) {
      return '归属不明确';
    }
    if (row.lastRunStatus.length === 0 && row.lastRunAt <= 0) {
      return '还没运行过';
    }
    const status = row.lastRunStatus.length > 0 ? row.lastRunStatus : '未知结果';
    const at = row.lastRunAt > 0 ? ' · ' + formatLocalTime(row.lastRunAt) : '';
    return '上次 ' + status + at;
  }

  build() {
    Column() {
      Row() {
        Text('‹')
          .fontSize(26)
          .fontColor(MobileColor.accentBlue)
          .width(36)
          .height(36)
          .textAlign(TextAlign.Center)
          .onClick((): void => {
            this.onBack();
          })
        Column() {
          Text('自动任务')
            .fontSize(MobileType.detailTitle)
            .fontWeight(FontWeight.Bold)
            .fontColor(MobileColor.textPrimary)
          Text(this.rows.length.toString() + ' 个任务')
            .fontSize(MobileType.meta)
            .fontColor(MobileColor.textSecondary)
        }
        .alignItems(HorizontalAlign.Start)
        .margin({ left: MobileSpacing.xs })
        .layoutWeight(1)
        Text('刷新')
          .fontSize(MobileType.rowSubtitle)
          .fontColor(MobileColor.accentBlue)
          .padding({ left: MobileSpacing.md, right: MobileSpacing.xs, top: MobileSpacing.sm, bottom: MobileSpacing.sm })
          .onClick((): void => {
            this.refresh();
          })
      }
      .width('100%')
      .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.sm })

      if (this.message.length > 0) {
        Text(this.message)
          .fontSize(MobileType.footnote)
          .fontColor(this.rows.length === 0 ? MobileColor.textMuted : MobileColor.statusAmberText)
          .width('100%')
          .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.md })
      }

      if (this.notice.length > 0) {
        Text(this.notice)
          .fontSize(MobileType.footnote)
          .fontColor(this.notice.indexOf('失败') >= 0 ? MobileColor.statusRed : MobileColor.statusGreen)
          .width('100%')
          .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.xs })
      }

      if (this.rows.length > 0) {
        List() {
          ListItem() {
            Column() {
              ForEach(this.rows, (row: AutomationRow, index: number) => {
                Column() {
                  Row() {
                    Text(row.name.length > 0 ? row.name : row.id)
                      .fontSize(MobileType.rowTitle)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(MobileColor.textPrimary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                    Text(row.enabled ? '启用' : '停用')
                      .fontSize(MobileType.meta)
                      .fontColor(row.enabled ? MobileColor.statusGreen : MobileColor.textMuted)
                  }
                  .width('100%')
                  Text(this.subtitle(row))
                    .fontSize(MobileType.meta)
                    .fontColor(MobileColor.textSecondary)
                    .width('100%')
                    .margin({ top: MobileSpacing.xxs })
                  Text(this.lastRunText(row))
                    .fontSize(MobileType.meta)
                    .fontColor(MobileColor.textMuted)
                    .width('100%')
                    .margin({ top: MobileSpacing.xxs })
                  if (row.prompt.length > 0) {
                    Text(row.prompt)
                      .fontSize(MobileType.meta)
                      .fontColor(MobileColor.textSecondary)
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                      .margin({ top: MobileSpacing.xs })
                  }
                  Row() {
                    Text(row.enabled ? '停用' : '启用')
                      .fontSize(MobileType.meta)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.busyId.length > 0 && this.busyId !== row.id
                        ? MobileColor.textMuted
                        : (row.enabled ? MobileColor.statusAmberText : MobileColor.statusGreen))
                      .padding({ top: MobileSpacing.xs, bottom: MobileSpacing.xs, right: MobileSpacing.md })
                      .onClick((): void => {
                        this.setEnabled(row, !row.enabled);
                      })
                    Text('立即运行')
                      .fontSize(MobileType.meta)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.busyId.length > 0 && this.busyId !== row.id
                        ? MobileColor.textMuted
                        : MobileColor.accentBlue)
                      .padding({ top: MobileSpacing.xs, bottom: MobileSpacing.xs })
                      .onClick((): void => {
                        this.runNow(row);
                      })
                    if (this.busyId === row.id) {
                      Text('处理中…')
                        .fontSize(MobileType.meta)
                        .fontColor(MobileColor.textMuted)
                        .margin({ left: MobileSpacing.sm })
                    }
                  }
                  .width('100%')
                  .margin({ top: MobileSpacing.xs })
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
                .padding({ left: MobileSpacing.lg, right: MobileSpacing.lg, top: MobileSpacing.md, bottom: MobileSpacing.md })
                .border({ width: { bottom: index < this.rows.length - 1 ? 1 : 0 }, color: MobileColor.separator })
              }, (row: AutomationRow) => row.id)
            }
            .width('100%')
            .backgroundColor(MobileColor.sheetGroup)
            .borderRadius(MobileRadii.surface)
          }
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.md })
        .scrollBar(BarState.Off)
      } else {
        Blank().layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
    .constraintSize({ maxWidth: CONTENT_MAX_WIDTH })
    .backgroundColor(MobileColor.groupedPage)
    .alignItems(HorizontalAlign.Start)
  }
}
