/**
 * 会话列表页（sessions page）：按工作区列出主机上的智能体会话标签（session.tabs.list），
 * 点某条进入聊天页。视觉与终端列表页一致：分组底色 + 单张圆角 16 卡片内多行分隔。
 */

import { SessionController } from '../common/session/session-controller';
import { ChatTabRow, parseChatTabs } from '../common/agent/agent-session-protocol';
import { MobileColor, MobileRadii, MobileSpacing, MobileType } from '../common/ui/mobile-theme';
import { CONTENT_MAX_WIDTH } from '../common/ui/breakpoints';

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
    const params: SessionTabsListParams = { worktree: 'id:' + this.worktree };
    controller.rpc.request('session.tabs.list', params).then((result: Object | null): void => {
      const rows = parseChatTabs(result);
      this.tabs = rows;
      this.message = rows.length === 0 ? '这个工作区还没有智能体会话' : '';
    }, (error: Object): void => {
      this.message = '加载会话失败：' + (error as Error).message;
    });
  }

  build() {
    Column() {
      Row() {
        if (!this.embedded) {
          Text('‹')
            .fontSize(26)
            .fontColor(MobileColor.accentBlue)
            .width(36)
            .height(36)
            .textAlign(TextAlign.Center)
            .onClick((): void => {
              this.onBack();
            })
        }
        Column() {
          Text('会话')
            .fontSize(MobileType.detailTitle)
            .fontWeight(FontWeight.Bold)
            .fontColor(MobileColor.textPrimary)
          Text(this.worktree.length > 0 ? this.worktree : '全部会话')
            .fontSize(MobileType.meta)
            .fontColor(MobileColor.textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .margin({ left: this.embedded ? 0 : MobileSpacing.xs })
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
          .fontColor(this.tabs.length === 0 ? MobileColor.textMuted : MobileColor.statusAmberText)
          .width('100%')
          .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.md })
      }

      if (this.tabs.length > 0) {
        List() {
          ListItem() {
            Column() {
              ForEach(this.tabs, (tab: ChatTabRow, index: number) => {
                Row() {
                  Column() {
                    Text(tab.title.length > 0 ? tab.title : tab.sessionId)
                      .fontSize(MobileType.rowTitle)
                      .fontColor(this.selectedSessionId === tab.sessionId ? MobileColor.accentBlue : MobileColor.textPrimary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text((tab.agent.length > 0 ? tab.agent + ' · ' : '') + tab.sessionId)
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
                .padding({ left: MobileSpacing.lg, right: MobileSpacing.lg, top: MobileSpacing.md, bottom: MobileSpacing.md })
                .border({ width: { bottom: index < this.tabs.length - 1 ? 1 : 0 }, color: MobileColor.separator })
                .onClick((): void => {
                  this.onOpenSession(tab.sessionId, tab.title, tab.agent);
                })
              }, (tab: ChatTabRow) => tab.tabId + ':' + tab.sessionId)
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
