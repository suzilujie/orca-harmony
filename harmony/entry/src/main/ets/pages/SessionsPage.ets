/**
 * 会话列表页（sessions page）：按工作区列出主机上的智能体会话标签（session.tabs.list），
 * 点某条进入聊天页。视觉沿用子页统一设计稿：DetailBar 顶栏 + 扁平白卡列表，
 * 副标用「智能体 · 会话 id 后 8 位」，选中项用淡红底 + 左侧 3px 红条标记。
 * 宽屏双列（embedded）时不显示返回按钮，由外层双列承载。
 */

import { SessionController } from '../common/session/session-controller';
import { WorktreePsRequest } from '../common/session/rpc-params';
import { ChatTabRow, parseChatTabs } from '../common/agent/agent-session-protocol';
import { MobileColor, MobileRadii, MobileSpacing, MobileType } from '../common/ui/mobile-theme';
import { CONTENT_MAX_WIDTH } from '../common/ui/breakpoints';
import { parseWorktreePs } from '../common/workspace/workspace-models';
import { headId, sessionPlaceholderTitle, worktreeNameOf } from '../common/workspace/display-names';
import { DetailBar } from '../components/DetailBar';
import { EmptyState, NoticeBanner, SkeletonRows } from '../components/StateViews';

interface SessionTabsListParams {
  worktree: string;
}

@Component
export struct SessionsPage {
  controller: SessionController | null = null;
  worktree: string = '';
  onOpenSession: (sessionId: string, title: string, agent: string) => void =
    (_sessionId: string, _title: string, _agent: string): void => {};
  onBack: () => void = () => {};
  @Prop embedded: boolean = false;
  @Prop selectedSessionId: string = '';
  @State private tabs: ChatTabRow[] = [];
  /** 首次加载（列表为空）显示骨架行 */
  @State private loading: boolean = false;
  @State private refreshing: boolean = false;
  @State private loadError: string = '';
  @State private worktreeName: string = '';

  aboutToAppear(): void {
    this.loadWorktreeName();
    this.refresh();
  }

  /** 取工作区友好名（分支短名 / 目录名），失败静默，副标题回退到短 id。 */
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
    const firstLoad = this.tabs.length === 0;
    this.loadError = '';
    if (firstLoad) {
      this.loading = true;
    } else {
      this.refreshing = true;
    }
    const params: SessionTabsListParams = { worktree: 'id:' + this.worktree };
    controller.rpc.request('session.tabs.list', params).then((result: Object | null): void => {
      this.tabs = parseChatTabs(result);
      this.loading = false;
      this.refreshing = false;
    }, (error: Object): void => {
      this.loading = false;
      this.refreshing = false;
      this.loadError = '加载会话失败：' + (error as Error).message;
    });
  }

  private displayWorktreeName(): string {
    if (this.worktree.length === 0) {
      return '';
    }
    return this.worktreeName.length > 0 ? this.worktreeName : headId(this.worktree);
  }

  private subtitle(): string {
    if (this.worktree.length === 0) {
      return '全部会话 · ' + this.tabs.length.toString() + ' 条会话';
    }
    return this.displayWorktreeName() + ' · ' + this.tabs.length.toString() + ' 条会话';
  }

  /** 会话标题统一用中文占位（忽略主机返回的原标题）；sessionId 后 8 位已放进标题，副标只留智能体名。 */
  private sessionTitle(tab: ChatTabRow): string {
    return sessionPlaceholderTitle(tab.sessionId);
  }

  private sessionSubtitle(tab: ChatTabRow): string {
    return tab.agent.length > 0 ? tab.agent : '智能体会话';
  }

  private isSelected(tab: ChatTabRow): boolean {
    return this.selectedSessionId.length > 0 && this.selectedSessionId === tab.sessionId;
  }

  private showSkeleton(): boolean {
    return this.loading && this.tabs.length === 0 && this.loadError.length === 0;
  }

  private showEmpty(): boolean {
    return !this.showSkeleton() && this.tabs.length === 0 && this.loadError.length === 0;
  }

  @Builder
  private sessionRow(tab: ChatTabRow, index: number) {
    Column() {
      Row() {
        Column() {
          Text(this.sessionTitle(tab))
            .fontSize(MobileType.rowTitle)
            .fontWeight(FontWeight.Medium)
            .fontColor(MobileColor.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text(this.sessionSubtitle(tab))
            .fontSize(MobileType.meta)
            .fontColor(MobileColor.textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
            .margin({ top: MobileSpacing.xxs })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        Text('›')
          .fontSize(MobileType.rowTitle)
          .fontColor(MobileColor.textMuted)
          .margin({ left: MobileSpacing.xs })
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: MobileSpacing.md, bottom: MobileSpacing.md })
      .onClick((): void => {
        this.onOpenSession(tab.sessionId, this.sessionTitle(tab), tab.agent);
      })

      if (index < this.tabs.length - 1) {
        Row()
          .width('100%')
          .height(1)
          .backgroundColor(MobileColor.separator)
      }
    }
    .width('100%')
    .backgroundColor(this.isSelected(tab) ? MobileColor.brandRedTint : MobileColor.sheetGroup)
    .border({ width: { left: this.isSelected(tab) ? 3 : 0 }, color: MobileColor.brandRed })
  }

  build() {
    Column() {
      DetailBar({
        title: '会话',
        subtitle: this.subtitle(),
        showBack: !this.embedded,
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

      if (this.showSkeleton()) {
        Column() {
          SkeletonRows()
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.md })
      } else if (this.tabs.length > 0) {
        List() {
          ListItem() {
            Column() {
              ForEach(this.tabs, (tab: ChatTabRow, index: number) => {
                this.sessionRow(tab, index);
              }, (tab: ChatTabRow) => tab.tabId + ':' + tab.sessionId)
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
            title: '这个工作区还没有智能体会话',
            hint: '回到工作区点「会话」发起，或从桌面端创建后再刷新',
            actionLabel: '刷新',
            actionPrimary: false,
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
