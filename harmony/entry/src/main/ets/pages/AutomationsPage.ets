/**
 * 自动任务列表页（automations page）：只读展示主机上归属当前设备的自动任务（automation.list），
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

@Component
export struct AutomationsPage {
  controller: SessionController | null = null;
  onBack: () => void = () => {};
  @State private rows: AutomationRow[] = [];
  @State private message: string = '正在加载…';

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
