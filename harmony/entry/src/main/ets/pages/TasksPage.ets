/**
 * 任务板页（task board page）：在一处查看三个任务源的议题列表。
 * GitHub 走 github.listWorkItems（需要主机上已建仓库，取 repo.list 第一条），
 * Linear 走 linear.listIssues，Jira 走 jira.listIssues；凭据或网络没配好时显示主机返回的错误文案。
 * 宽屏（≥600vp）内容仍然单列居中，不另做双列。
 */

import { SessionController } from '../common/session/session-controller';
import { RepoListRequest } from '../common/session/rpc-params';
import { parseRepoList, RepoRow } from '../common/workspace/workspace-models';
import {
  parseGitHubWorkItems,
  parseJiraIssues,
  parseLinearIssues,
  TASK_SOURCES,
  TaskItemRow,
  TaskSourceKey
} from '../common/tasks/task-models';
import { MobileColor, MobileRadii, MobileSpacing, MobileType } from '../common/ui/mobile-theme';
import { CONTENT_MAX_WIDTH } from '../common/ui/breakpoints';
import { BrandMark } from '../components/BrandMark';

interface TaskSourceDefView {
  key: TaskSourceKey;
  label: string;
}

interface GitHubWorkItemsParams {
  repo: string;
  limit: number;
}

interface MessagesParams {
  limit: number;
}

@Component
export struct TasksPage {
  controller: SessionController | null = null;
  @State private source: TaskSourceKey = 'github';
  @State private rows: TaskItemRow[] = [];
  @State private repos: RepoRow[] = [];
  @State private message: string = '正在加载…';
  @State private busy: boolean = false;

  aboutToAppear(): void {
    this.loadRepos();
    this.loadSource('github');
  }

  private loadRepos(): void {
    const controller = this.controller;
    if (controller === null) {
      return;
    }
    const params: RepoListRequest = {};
    controller.rpc.request('repo.list', params).then((result: Object | null): void => {
      this.repos = parseRepoList(result);
      if (this.source === 'github' && this.repos.length > 0) {
        this.loadSource('github');
      }
    }, (): void => {});
  }

  private loadSource(source: TaskSourceKey): void {
    const controller = this.controller;
    if (controller === null) {
      this.message = '未连接';
      return;
    }
    this.source = source;
    this.busy = true;
    this.rows = [];
    this.message = '正在加载…';
    if (source === 'github') {
      if (this.repos.length === 0) {
        this.busy = false;
        this.message = '主机上没有登记仓库，先在桌面端添加仓库';
        return;
      }
      const params: GitHubWorkItemsParams = { repo: this.repos[0].id, limit: 30 };
      controller.rpc.request('github.listWorkItems', params).then((result: Object | null): void => {
        this.busy = false;
        const rows = parseGitHubWorkItems(result);
        this.rows = rows;
        this.message = rows.length === 0 ? 'GitHub 上没有取到工作项' : '';
      }, (error: Object): void => {
        this.busy = false;
        this.message = 'GitHub 加载失败：' + (error as Error).message;
      });
      return;
    }
    const params: MessagesParams = { limit: 30 };
    const method = source === 'linear' ? 'linear.listIssues' : 'jira.listIssues';
    controller.rpc.request(method, params).then((result: Object | null): void => {
      this.busy = false;
      const rows = source === 'linear' ? parseLinearIssues(result) : parseJiraIssues(result);
      this.rows = rows;
      this.message = rows.length === 0 ? '这个任务源没有取到议题' : '';
    }, (error: Object): void => {
      this.busy = false;
      this.message = (source === 'linear' ? 'Linear' : 'Jira') + ' 加载失败：' + (error as Error).message;
    });
  }

  private subtitle(): string {
    const repo = this.repos.length > 0 ? this.repos[0].name : '';
    return this.source === 'github' && repo.length > 0 ? '仓库 ' + repo : '任务源';
  }

  build() {
    Column() {
      Row() {
        BrandMark({ markSize: 22 })
        Column() {
          Text('任务板')
            .fontSize(MobileType.pageTitle)
            .fontWeight(FontWeight.Bold)
            .fontColor(MobileColor.textPrimary)
          Text(this.subtitle())
            .fontSize(MobileType.meta)
            .fontColor(MobileColor.textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .margin({ left: MobileSpacing.sm })
        .layoutWeight(1)
        Text('刷新')
          .fontSize(MobileType.rowSubtitle)
          .fontColor(MobileColor.accentBlue)
          .padding({ left: MobileSpacing.md, right: MobileSpacing.xs, top: MobileSpacing.sm, bottom: MobileSpacing.sm })
          .onClick((): void => {
            this.loadRepos();
            this.loadSource(this.source);
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row() {
        ForEach(TASK_SOURCES, (item: TaskSourceDefView) => {
          Text(item.label)
            .fontSize(MobileType.meta)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.source === item.key ? MobileColor.onAccent : MobileColor.textSecondary)
            .padding({ left: MobileSpacing.md, right: MobileSpacing.md, top: MobileSpacing.xsm, bottom: MobileSpacing.xsm })
            .backgroundColor(this.source === item.key ? MobileColor.accentBlue : MobileColor.sheetGroup)
            .border({ width: 1, color: this.source === item.key ? MobileColor.accentBlue : MobileColor.separator })
            .borderRadius(MobileRadii.pill)
            .margin({ right: MobileSpacing.sm })
            .onClick((): void => {
              if (!this.busy) {
                this.loadSource(item.key);
              }
            })
        }, (item: TaskSourceDefView) => item.key)
      }
      .width('100%')
      .margin({ top: MobileSpacing.md })

      if (this.message.length > 0) {
        Text(this.message)
          .fontSize(MobileType.footnote)
          .fontColor(this.rows.length === 0 ? MobileColor.textMuted : MobileColor.statusAmberText)
          .width('100%')
          .margin({ top: MobileSpacing.sm })
      }

      if (this.rows.length > 0) {
        List() {
          ListItem() {
            Column() {
              ForEach(this.rows, (row: TaskItemRow, index: number) => {
                Column() {
                  Text(row.title)
                    .fontSize(MobileType.rowTitle)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(MobileColor.textPrimary)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                  Text(row.subtitle)
                    .fontSize(MobileType.meta)
                    .fontColor(MobileColor.textSecondary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                    .margin({ top: MobileSpacing.xxs })
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
                .padding({ left: MobileSpacing.lg, right: MobileSpacing.lg, top: MobileSpacing.md, bottom: MobileSpacing.md })
                .border({ width: { bottom: index < this.rows.length - 1 ? 1 : 0 }, color: MobileColor.separator })
              }, (row: TaskItemRow) => row.id)
            }
            .width('100%')
            .backgroundColor(MobileColor.sheetGroup)
            .borderRadius(MobileRadii.surface)
          }
        }
        .width('100%')
        .layoutWeight(1)
        .margin({ top: MobileSpacing.md })
        .scrollBar(BarState.Off)
      } else {
        Blank().layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
    .constraintSize({ maxWidth: CONTENT_MAX_WIDTH })
    .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.lg })
    .backgroundColor(MobileColor.groupedPage)
    .alignItems(HorizontalAlign.Start)
  }
}
