/**
 * 工作区页（workspaces page）：顶部 HUD 展示连接状态与概览，支持搜索与「有终端」筛选，
 * 点卡片按钮进终端列表或改动页。连接未就绪时显示等待文案，变为已连接后自动加载。
 */

import { SessionController } from '../common/session/session-controller';
import { RepoListRequest, WorktreePsRequest } from '../common/session/rpc-params';
import { DirectConnectionState } from '../common/transport/direct-connection-supervisor';
import { TechTheme } from '../common/ui/tech-theme';
import { parseRepoList, parseWorktreePs, RepoRow, WorktreeRow } from '../common/workspace/workspace-models';

@Component
export struct WorkspacesPage {
  controller: SessionController | null = null;
  endpoint: string = '';
  @Prop @Watch('onConnectionStateChange') connectionState: DirectConnectionState = 'idle';
  onOpenTerminals: (worktree: string) => void = (_worktree: string): void => {};
  onOpenDiff: (worktree: string) => void = (_worktree: string): void => {};
  @State private worktrees: WorktreeRow[] = [];
  @State private repos: RepoRow[] = [];
  @State private message: string = '正在加载…';
  @State private keyword: string = '';
  @State private onlyWithTerminal: boolean = false;

  aboutToAppear(): void {
    this.onConnectionStateChange();
  }

  onConnectionStateChange(): void {
    if (this.connectionState === 'connected') {
      this.refresh();
      return;
    }
    this.message = this.waitingText();
  }

  private waitingText(): string {
    return this.connectionState === 'waiting' ? '已断开，等待重连…' : '正在连接…';
  }

  private refresh(): void {
    const controller = this.controller;
    if (controller === null) {
      this.message = '未连接';
      return;
    }
    if (this.connectionState !== 'connected') {
      this.message = this.waitingText();
      return;
    }
    this.message = '正在加载…';
    const worktreeParams: WorktreePsRequest = {};
    controller.rpc.request('worktree.ps', worktreeParams).then((result: Object | null): void => {
      const rows = parseWorktreePs(result);
      this.worktrees = rows;
      this.message = rows.length === 0 ? '没有工作区' : '';
    }, (error: Object): void => {
      this.message = '加载工作区失败：' + (error as Error).message;
    });
    const repoParams: RepoListRequest = {};
    controller.rpc.request('repo.list', repoParams).then((result: Object | null): void => {
      this.repos = parseRepoList(result);
    }, (): void => {});
  }

  private totalTerminals(): number {
    let total = 0;
    for (let i = 0; i < this.worktrees.length; i++) {
      total += this.worktrees[i].liveTerminalCount;
    }
    return total;
  }

  private visibleWorktrees(): WorktreeRow[] {
    const keyword = this.keyword.trim().toLowerCase();
    const rows: WorktreeRow[] = [];
    for (let i = 0; i < this.worktrees.length; i++) {
      const row = this.worktrees[i];
      if (this.onlyWithTerminal && row.liveTerminalCount <= 0) {
        continue;
      }
      if (keyword.length > 0 && row.branch.toLowerCase().indexOf(keyword) < 0 &&
        row.path.toLowerCase().indexOf(keyword) < 0) {
        continue;
      }
      rows.push(row);
    }
    return rows;
  }

  private stateText(): string {
    if (this.connectionState === 'connected') {
      return 'LIVE · E2EE';
    }
    if (this.connectionState === 'waiting') {
      return 'RETRYING';
    }
    if (this.connectionState === 'connecting') {
      return 'LINKING';
    }
    return 'OFFLINE';
  }

  private stateColor(): string {
    if (this.connectionState === 'connected') {
      return TechTheme.ok;
    }
    if (this.connectionState === 'waiting') {
      return TechTheme.warn;
    }
    if (this.connectionState === 'connecting') {
      return TechTheme.accent;
    }
    return TechTheme.dim;
  }

  build() {
    Column() {
      Column() {
        Row() {
          Text('ORCA // LINK')
            .fontSize(10)
            .fontFamily('monospace')
            .letterSpacing(2)
            .fontColor(TechTheme.cyanSoft)
          Blank()
          Row() {
            Row()
              .width(8)
              .height(8)
              .borderRadius(4)
              .backgroundColor(this.stateColor())
            Text(this.stateText())
              .fontSize(10)
              .fontFamily('monospace')
              .fontColor(TechTheme.inkText)
              .margin({ left: 5 })
          }
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .borderRadius(999)
          .backgroundColor(TechTheme.inkCyan)
          .border({ width: 1, color: TechTheme.inkLine })
        }
        .width('100%')

        Text('工作区')
          .fontSize(24)
          .fontWeight(FontWeight.Bold)
          .fontColor('#ffffff')
          .width('100%')
          .margin({ top: 4 })

        Text(this.endpoint.length > 0 ? this.endpoint : '未配对主机')
          .fontSize(11)
          .fontFamily('monospace')
          .fontColor(TechTheme.inkMuted)
          .width('100%')
          .margin({ top: 6 })

        Row() {
          Text(this.worktrees.length.toString())
            .fontSize(11)
            .fontFamily('monospace')
            .fontColor(TechTheme.cyanSoft)
          Text(' WORKTREES · ')
            .fontSize(11)
            .fontFamily('monospace')
            .fontColor(TechTheme.inkMuted)
          Text(this.repos.length.toString())
            .fontSize(11)
            .fontFamily('monospace')
            .fontColor(TechTheme.cyanSoft)
          Text(' REPOS · ')
            .fontSize(11)
            .fontFamily('monospace')
            .fontColor(TechTheme.inkMuted)
          Text(this.totalTerminals().toString())
            .fontSize(11)
            .fontFamily('monospace')
            .fontColor(TechTheme.cyanSoft)
          Text(' TERMINAL')
            .fontSize(11)
            .fontFamily('monospace')
            .fontColor(TechTheme.inkMuted)
        }
        .width('100%')
        .margin({ top: 4 })
      }
      .width('100%')
      .padding({ left: 15, right: 15, top: 13, bottom: 13 })
      .borderRadius(20)
      .linearGradient({
        angle: 135,
        colors: [[TechTheme.ink, 0], [TechTheme.inkMid, 0.62], [TechTheme.inkCyan, 1]]
      })
      .shadow({ radius: 24, color: TechTheme.shadowInk, offsetX: 0, offsetY: 10 })

      Row() {
        TextInput({ placeholder: '搜索分支或路径…', text: this.keyword })
          .layoutWeight(1)
          .height(42)
          .fontSize(13)
          .fontColor(TechTheme.text)
          .placeholderColor(TechTheme.dim)
          .backgroundColor(TechTheme.surface)
          .borderRadius(14)
          .border({ width: 1, color: TechTheme.border })
          .caretColor(TechTheme.accent)
          .onChange((value: string): void => {
            this.keyword = value;
          })
        Text('刷新')
          .fontSize(12)
          .fontColor(TechTheme.text)
          .padding({ left: 12, right: 12, top: 11, bottom: 11 })
          .backgroundColor(TechTheme.surface)
          .borderRadius(14)
          .border({ width: 1, color: TechTheme.border })
          .margin({ left: 8 })
          .onClick((): void => {
            this.refresh();
          })
      }
      .width('100%')
      .margin({ top: 12 })

      Row() {
        Text('全部 ' + this.worktrees.length.toString())
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor('#ffffff')
          .padding({ left: 14, right: 14, top: 6, bottom: 6 })
          .borderRadius(999)
          .linearGradient({ angle: 135, colors: [[TechTheme.accent, 0], [TechTheme.cyan, 1]] })
          .onClick((): void => {
            this.onlyWithTerminal = false;
          })
        Text('有终端 ' + this.totalTerminals().toString())
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.onlyWithTerminal ? '#ffffff' : TechTheme.muted)
          .padding({ left: 14, right: 14, top: 6, bottom: 6 })
          .borderRadius(999)
          .backgroundColor(this.onlyWithTerminal ? TechTheme.ink : TechTheme.surface)
          .border({ width: 1, color: TechTheme.border })
          .margin({ left: 8 })
          .onClick((): void => {
            this.onlyWithTerminal = true;
          })
        Blank()
        Text('SYNCED')
          .fontSize(10)
          .fontFamily('monospace')
          .fontColor(TechTheme.dim)
      }
      .width('100%')
      .margin({ top: 10 })

      if (this.message.length > 0) {
        Text(this.message)
          .fontSize(12)
          .fontColor(TechTheme.warnText)
          .width('100%')
          .margin({ top: 8 })
      }

      List() {
        ForEach(this.visibleWorktrees(), (row: WorktreeRow, index: number) => {
          ListItem() {
            Row() {
              if (index === 0) {
                Row()
                  .width(3)
                  .height(64)
                  .borderRadius(2)
                  .margin({ right: 10 })
                  .linearGradient({ angle: 180, colors: [[TechTheme.accent, 0], [TechTheme.cyan, 1]] })
              }
              Column() {
                Row() {
                  Text(row.branch.length > 0 ? row.branch : row.id)
                    .fontSize(13)
                    .fontWeight(FontWeight.Bold)
                    .fontFamily('monospace')
                    .fontColor(TechTheme.text)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                  Text(row.liveTerminalCount > 0 ? row.liveTerminalCount.toString() + ' 终端'
                    : row.liveTerminalCount.toString() + 'T')
                    .fontSize(11)
                    .fontColor(row.liveTerminalCount > 0 ? TechTheme.accent : TechTheme.dim)
                    .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                    .backgroundColor(row.liveTerminalCount > 0 ? TechTheme.accentSoft : TechTheme.surfaceSoft)
                    .borderRadius(999)
                }
                .width('100%')

                Text(row.path)
                  .fontSize(11)
                  .fontFamily('monospace')
                  .fontColor(TechTheme.muted)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
                  .margin({ top: 3 })

                Row() {
                  Text('终端')
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#ffffff')
                    .padding({ left: 16, right: 16, top: 7, bottom: 7 })
                    .borderRadius(999)
                    .linearGradient({ angle: 135, colors: [[TechTheme.accent, 0], [TechTheme.cyan, 1]] })
                    .shadow({ radius: 12, color: TechTheme.shadowBrand, offsetX: 0, offsetY: 4 })
                    .onClick((): void => {
                      this.onOpenTerminals(row.id);
                    })
                  Text('改动')
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(TechTheme.text)
                    .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                    .borderRadius(999)
                    .backgroundColor(TechTheme.surface)
                    .border({ width: 1, color: TechTheme.border })
                    .margin({ left: 8 })
                    .onClick((): void => {
                      this.onOpenDiff(row.id);
                    })
                }
                .width('100%')
                .margin({ top: 9 })
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')
            .padding(12)
            .backgroundColor(TechTheme.surface)
            .borderRadius(16)
            .border({ width: 1, color: index === 0 ? TechTheme.borderBlue : TechTheme.border })
            .shadow({ radius: 14, color: TechTheme.shadowSoft, offsetX: 0, offsetY: 4 })
            .margin({ bottom: 10 })
          }
        }, (row: WorktreeRow) => row.id)
      }
      .width('100%')
      .layoutWeight(1)
      .margin({ top: 10 })
      .scrollBar(BarState.Off)

      if (this.repos.length > 0) {
        Text('仓库 ' + this.repos.length.toString() + ' 个：' + this.repos[0].name +
          (this.repos.length > 1 ? ' 等' : ''))
          .fontSize(11)
          .fontColor(TechTheme.dim)
          .width('100%')
          .margin({ top: 2, bottom: 6 })
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: 16, right: 16, top: 10 })
    .backgroundColor(TechTheme.bg)
    .alignItems(HorizontalAlign.Start)
  }
}
