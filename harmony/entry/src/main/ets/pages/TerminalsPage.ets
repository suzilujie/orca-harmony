/**
 * 终端列表页（terminals page）：按工作区筛选 terminal.list（未指定时列出全部），点某条终端进入实时终端页。
 * 视觉沿用子页统一设计稿：DetailBar 顶栏 + 扁平白卡列表，行内状态点 + 标题/友好副标 + 在线徽标 + 中性箭头；
 * 首次加载骨架行、空态分「这个工作区还没有终端 / 还没有终端」、错误琥珀条带重试。
 */

import { SessionController } from '../common/session/session-controller';
import { TerminalListRequest, WorktreePsRequest } from '../common/session/rpc-params';
import { MobileColor, MobileRadii, MobileSpacing, MobileType } from '../common/ui/mobile-theme';
import { CONTENT_MAX_WIDTH } from '../common/ui/breakpoints';
import { parseTerminalList, parseWorktreePs, TerminalRow } from '../common/workspace/workspace-models';
import { headId, stripBranchPrefix, tailId, worktreeNameOf } from '../common/workspace/display-names';
import { DetailBar } from '../components/DetailBar';
import { EmptyState, NoticeBanner, SkeletonRows } from '../components/StateViews';

interface CreateTerminalTabParams {
  worktree: string;
}

interface CreatedTerminalTab {
  handle: string;
  tabId: string;
}

/** 读取 session.tabs.createTerminal 的回包：只关心新标签 id 与可订阅的终端句柄 */
function parseCreatedTerminalTab(result: Object | null): CreatedTerminalTab | null {
  if (result === null || typeof result !== 'object' || Array.isArray(result)) {
    return null;
  }
  const root = result as Record<string, Object | null>;
  const tab = root['tab'];
  if (tab === null || typeof tab !== 'object' || Array.isArray(tab)) {
    return null;
  }
  const fields = tab as Record<string, Object | null>;
  const id = fields['id'];
  const terminal = fields['terminal'];
  return {
    tabId: typeof id === 'string' ? id : '',
    handle: typeof terminal === 'string' ? terminal : ''
  };
}

@Component
export struct TerminalsPage {
  controller: SessionController | null = null;
  worktree: string = '';
  onOpenTerminal: (handle: string) => void = (_handle: string): void => {};
  onBack: () => void = () => {};
  @State private terminals: TerminalRow[] = [];
  /** 首次加载（列表为空）显示骨架行 */
  @State private loading: boolean = false;
  /** 已有列表时的刷新，顶栏刷新按钮转圈并禁点 */
  @State private refreshing: boolean = false;
  @State private loadError: string = '';
  /** 新建链路的业务提示（失败原因或未返回句柄） */
  @State private notice: string = '';
  @State private creating: boolean = false;
  @State private worktreeName: string = '';

  aboutToAppear(): void {
    this.loadWorktreeName();
    this.refresh();
  }

  /** 取工作区友好名（分支短名 / 目录名），失败静默，副标题回退到首条终端分支或短 id。 */
  private loadWorktreeName(): void {
    if (this.worktree.length === 0) {
      this.worktreeName = '';
      return;
    }
    const controller = this.controller;
    if (controller === null) {
      return;
    }
    const params: WorktreePsRequest = {};
    controller.rpc.request('worktree.ps', params).then((result: Object | null): void => {
      this.worktreeName = worktreeNameOf(parseWorktreePs(result), this.worktree);
    }, (_error: Object): void => {});
  }

  private refresh(): void {
    const controller = this.controller;
    if (controller === null) {
      this.loadError = '未连接';
      this.loading = false;
      this.refreshing = false;
      return;
    }
    const firstLoad = this.terminals.length === 0;
    this.loadError = '';
    if (firstLoad) {
      this.loading = true;
    } else {
      this.refreshing = true;
    }
    const params: TerminalListRequest = { includePreview: false, limit: 50 };
    if (this.worktree.length > 0) {
      params.worktree = this.worktree;
    }
    controller.rpc.request('terminal.list', params).then((result: Object | null): void => {
      this.terminals = parseTerminalList(result);
      this.loading = false;
      this.refreshing = false;
    }, (error: Object): void => {
      this.loading = false;
      this.refreshing = false;
      this.loadError = '加载终端失败：' + (error as Error).message;
    });
  }

  private canCreate(): boolean {
    return this.worktree.length > 0 && !this.creating;
  }

  private createTerminal(): void {
    const controller = this.controller;
    if (controller === null) {
      this.notice = '未连接';
      return;
    }
    if (this.worktree.length === 0) {
      this.notice = '请从工作区卡片进入后再新建终端';
      return;
    }
    if (this.creating) {
      return;
    }
    this.creating = true;
    this.notice = '';
    const params: CreateTerminalTabParams = { worktree: 'id:' + this.worktree };
    controller.rpc.request('session.tabs.createTerminal', params).then((result: Object | null): void => {
      const created = parseCreatedTerminalTab(result);
      this.creating = false;
      if (created === null) {
        this.notice = '主机没有返回新终端信息';
        return;
      }
      if (created.handle.length > 0) {
        this.onOpenTerminal(created.handle);
      } else {
        this.refresh();
      }
    }, (error: Object): void => {
      this.creating = false;
      this.notice = '新建终端失败：' + (error as Error).message;
    });
  }

  /** 工作区友好名：优先 worktree.ps 解析结果，其次首条终端分支，再退回短 id。 */
  private displayWorktreeName(): string {
    if (this.worktree.length === 0) {
      return '';
    }
    if (this.worktreeName.length > 0) {
      return this.worktreeName;
    }
    if (this.terminals.length > 0 && this.terminals[0].branch.length > 0) {
      return stripBranchPrefix(this.terminals[0].branch);
    }
    return headId(this.worktree);
  }

  private subtitle(): string {
    if (this.worktree.length === 0) {
      return '全部终端 · ' + this.terminals.length.toString();
    }
    return this.displayWorktreeName() + ' · ' + this.terminals.length.toString() + ' 个终端';
  }

  private lineSubtitle(row: TerminalRow): string {
    const branch = row.branch.length > 0 ? stripBranchPrefix(row.branch) + ' · ' : '';
    return branch + tailId(row.handle);
  }

  private showSkeleton(): boolean {
    return this.loading && this.terminals.length === 0 && this.loadError.length === 0;
  }

  private showEmpty(): boolean {
    return !this.showSkeleton() && this.terminals.length === 0 && this.loadError.length === 0;
  }

  @Builder
  private terminalRow(row: TerminalRow, index: number) {
    Column() {
      Row() {
        Row()
          .width(8)
          .height(8)
          .borderRadius(MobileRadii.pill)
          .backgroundColor(row.connected ? MobileColor.statusGreen : MobileColor.textMuted)
          .margin({ right: MobileSpacing.md })
        Column() {
          Text(row.title)
            .fontSize(MobileType.rowTitle)
            .fontWeight(FontWeight.Medium)
            .fontColor(MobileColor.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Row() {
            Text(this.lineSubtitle(row))
              .fontSize(MobileType.meta)
              .fontColor(MobileColor.textSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: '72%' })
            if (!row.writable) {
              Text('只读')
                .fontSize(MobileType.badge)
                .fontColor(MobileColor.textSecondary)
                .backgroundColor(MobileColor.bgRaised)
                .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                .borderRadius(MobileRadii.pill)
                .margin({ left: MobileSpacing.xsm })
            }
          }
          .alignItems(VerticalAlign.Center)
          .width('100%')
          .margin({ top: MobileSpacing.xxs })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text(row.connected ? '在线' : '离线')
          .fontSize(MobileType.badge)
          .fontWeight(row.connected ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(row.connected ? MobileColor.statusGreen : MobileColor.textMuted)
          .backgroundColor(row.connected ? MobileColor.statusGreenTint : MobileColor.bgRaised)
          .padding({ left: MobileSpacing.xsm, right: MobileSpacing.xsm, top: 3, bottom: 3 })
          .borderRadius(MobileRadii.pill)
          .margin({ left: MobileSpacing.sm })
        Text('›')
          .fontSize(MobileType.rowTitle)
          .fontColor(MobileColor.textMuted)
          .margin({ left: MobileSpacing.xs })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 14, right: 14, top: MobileSpacing.md, bottom: MobileSpacing.md })
      .onClick((): void => {
        this.onOpenTerminal(row.handle);
      })

      if (index < this.terminals.length - 1) {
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
        title: '终端',
        subtitle: this.subtitle(),
        showBack: true,
        onBack: (): void => {
          this.onBack();
        },
        primaryText: this.creating ? '新建中' : '新建',
        primaryEnabled: this.canCreate(),
        onPrimary: (): void => {
          this.createTerminal();
        },
        refreshable: true,
        refreshing: this.loading || this.refreshing,
        refreshEnabled: !this.loading && !this.refreshing,
        onRefresh: (): void => {
          this.refresh();
        }
      })

      if (this.worktree.length === 0) {
        Column() {
          NoticeBanner({ text: '从工作区卡片的「终端」进入后可新建终端', tone: 'neutral' })
        }
        .width('100%')
        .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.xs })
      }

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
          NoticeBanner({
            text: this.notice,
            tone: 'amber',
            actionLabel: '重试',
            onAction: (): void => {
              this.createTerminal();
            }
          })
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
      } else if (this.terminals.length > 0) {
        List() {
          ListItem() {
            Column() {
              ForEach(this.terminals, (row: TerminalRow, index: number) => {
                this.terminalRow(row, index);
              }, (row: TerminalRow) => row.handle)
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
            title: this.worktree.length > 0 ? '这个工作区还没有终端' : '还没有终端',
            hint: this.worktree.length > 0 ? '新建一个终端标签，在手机上直接敲命令' : '在桌面端或工作区卡片里新建终端后刷新',
            actionLabel: this.worktree.length > 0 ? '新建终端' : '刷新',
            actionPrimary: this.worktree.length > 0,
            onAction: (): void => {
              if (this.worktree.length > 0) {
                this.createTerminal();
              } else {
                this.refresh();
              }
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
