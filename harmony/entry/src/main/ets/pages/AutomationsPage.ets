/**
 * 自动任务页（automations page）：展示主机上归属当前设备的自动任务（automation.list），
 * 支持启用 / 停用（automation.update 的 enabled 字段）与立即运行（automation.runNow），
 * 显示名称、启用状态、触发节奏、下次运行时间与最近一次运行状态。
 * 视觉沿用子页统一设计稿：DetailBar 顶栏 + 扁平白卡列表，启用/停用改绿/灰 tint 徽标，
 * 操作文字统一（立即运行保留红色主操作），首次加载骨架行，空态带刷新按钮，错误琥珀条带重试。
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
import { DetailBar } from '../components/DetailBar';
import { EmptyState, NoticeBanner, SkeletonRows } from '../components/StateViews';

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
  /** 首次加载（列表为空）显示骨架行 */
  @State private loading: boolean = false;
  @State private refreshing: boolean = false;
  @State private loadError: string = '';
  @State private notice: string = '';
  @State private busyId: string = '';

  aboutToAppear(): void {
    this.refresh();
  }

  private refresh(): void {
    const controller = this.controller;
    if (controller === null) {
      this.loadError = '未连接';
      this.loading = false;
      this.refreshing = false;
      return;
    }
    const firstLoad = this.rows.length === 0;
    this.loadError = '';
    if (firstLoad) {
      this.loading = true;
    } else {
      this.refreshing = true;
    }
    const params: AutomationListParams = {};
    controller.rpc.request('automation.list', params).then((result: Object | null): void => {
      this.rows = parseAutomationList(result);
      this.loading = false;
      this.refreshing = false;
    }, (error: Object): void => {
      this.loading = false;
      this.refreshing = false;
      this.loadError = '加载自动任务失败：' + (error as Error).message;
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

  private subtitle(): string {
    if (this.loading && this.rows.length === 0) {
      return '正在读取…';
    }
    return this.rows.length.toString() + ' 个任务';
  }

  private pageSubtitle(row: AutomationRow): string {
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

  private noticeTone(): string {
    return this.notice.indexOf('失败') >= 0 ? 'amber' : 'green';
  }

  private showSkeleton(): boolean {
    return this.loading && this.rows.length === 0 && this.loadError.length === 0;
  }

  private showEmpty(): boolean {
    return !this.showSkeleton() && this.rows.length === 0 && this.loadError.length === 0;
  }

  @Builder
  private automationRow(row: AutomationRow, index: number) {
    Column() {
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
            .fontSize(MobileType.badge)
            .fontWeight(row.enabled ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(row.enabled ? MobileColor.statusGreen : MobileColor.textMuted)
            .backgroundColor(row.enabled ? MobileColor.statusGreenTint : MobileColor.bgRaised)
            .padding({ left: MobileSpacing.xsm, right: MobileSpacing.xsm, top: 3, bottom: 3 })
            .borderRadius(MobileRadii.pill)
            .margin({ left: MobileSpacing.sm })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text(this.pageSubtitle(row))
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
              ? MobileColor.textMuted : MobileColor.textSecondary)
            .padding({ top: MobileSpacing.xs, bottom: MobileSpacing.xs, right: MobileSpacing.md })
            .onClick((): void => {
              this.setEnabled(row, !row.enabled);
            })
          Text('立即运行')
            .fontSize(MobileType.meta)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.busyId.length > 0 && this.busyId !== row.id
              ? MobileColor.textMuted : MobileColor.brandRed)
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
        .alignItems(VerticalAlign.Center)
        .margin({ top: MobileSpacing.xs })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 14, right: 14, top: MobileSpacing.md, bottom: MobileSpacing.md })

      if (index < this.rows.length - 1) {
        Row()
          .width('100%')
          .height(1)
          .backgroundColor(MobileColor.separator)
      }
    }
    .width('100%')
  }

  build() {
    Column() {
      DetailBar({
        title: '自动任务',
        subtitle: this.subtitle(),
        showBack: true,
        onBack: (): void => {
          this.onBack();
        },
        refreshable: true,
        refreshing: this.loading || this.refreshing,
        refreshEnabled: !this.loading && !this.refreshing,
        onRefresh: (): void => {
          this.refresh();
        }
      })

      if (this.loadError.length > 0) {
        Column() {
          NoticeBanner({
            text: this.loadError,
            tone: 'amber',
            actionLabel: '重试',
            onAction: (): void => {
              this.refresh();
            }
          })
        }
        .width('100%')
        .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.xs })
      }

      if (this.notice.length > 0) {
        Column() {
          NoticeBanner({ text: this.notice, tone: this.noticeTone() })
        }
        .width('100%')
        .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.xs })
      }

      if (this.showSkeleton()) {
        Column() {
          SkeletonRows()
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.md })
      } else if (this.rows.length > 0) {
        List() {
          ListItem() {
            Column() {
              ForEach(this.rows, (row: AutomationRow, index: number) => {
                this.automationRow(row, index);
              }, (row: AutomationRow) => row.id)
            }
            .width('100%')
            .backgroundColor(MobileColor.sheetGroup)
            .border({ width: 1, color: MobileColor.separator })
            .borderRadius(MobileRadii.surface)
            .clip(true)
          }
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.md })
        .scrollBar(BarState.Off)
      } else if (this.showEmpty()) {
        Column() {
          EmptyState({
            title: '还没有归属这台设备的自动任务',
            hint: '在桌面端为该设备创建或分配自动任务后刷新',
            actionLabel: '刷新',
            actionPrimary: true,
            onAction: (): void => {
              this.refresh();
            }
          })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .padding({ bottom: 60 })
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
