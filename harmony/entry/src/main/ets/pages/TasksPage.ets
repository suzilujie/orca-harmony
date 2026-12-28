/**
 * 任务板页（task board page）：在一处查看三个任务源的议题列表。
 * GitHub 走 github.listWorkItems（需要主机上已建仓库，取 repo.list 第一条），
 * Linear 走 linear.listIssues，Jira 走 jira.listIssues；凭据或网络没配好时走琥珀提示条（带重试）。
 * 视觉沿用子页统一设计稿：页头星标 + 刷新图标按钮、通栏灰底白选分段控件、扁平白卡列表与居中空态。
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
import { headId } from '../common/workspace/display-names';
import { BrandMark } from '../components/BrandMark';
import { EmptyState, NoticeBanner, SkeletonRows } from '../components/StateViews';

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

const EMPTY_HINT = '凭据或网络异常会在这里给出主机返回的原因';

@Component
export struct TasksPage {
  controller: SessionController | null = null;
  @State private source: TaskSourceKey = 'github';
  @State private rows: TaskItemRow[] = [];
  @State private repos: RepoRow[] = [];
  @State private busy: boolean = false;
  /** 错误或业务提示（凭据缺失、未登记仓库、RPC 失败），走琥珀提示条并带重试 */
  @State private bannerText: string = '';

  aboutToAppear(): void {
    this.reload();
  }

  /** 先读仓库列表，再按当前数据源拉取任务；仓库列表失败不阻断 Linear / Jira。 */
  private reload(): void {
    const controller = this.controller;
    if (controller === null) {
      this.busy = false;
      this.bannerText = '未连接';
      return;
    }
    this.busy = true;
    this.bannerText = '';
    const params: RepoListRequest = {};
    controller.rpc.request('repo.list', params).then((result: Object | null): void => {
      this.repos = parseRepoList(result);
      this.loadSource(this.source);
    }, (_error: Object): void => {
      this.repos = [];
      this.loadSource(this.source);
    });
  }

  private loadSource(source: TaskSourceKey): void {
    const controller = this.controller;
    if (controller === null) {
      this.busy = false;
      this.bannerText = '未连接';
      return;
    }
    this.source = source;
    this.busy = true;
    this.rows = [];
    this.bannerText = '';
    if (source === 'github') {
      if (this.repos.length === 0) {
        this.busy = false;
        this.bannerText = '主机上没有登记仓库，先在桌面端添加仓库';
        return;
      }
      const params: GitHubWorkItemsParams = { repo: this.repos[0].id, limit: 30 };
      controller.rpc.request('github.listWorkItems', params).then((result: Object | null): void => {
        this.busy = false;
        this.rows = parseGitHubWorkItems(result);
      }, (error: Object): void => {
        this.busy = false;
        this.bannerText = 'GitHub 加载失败：' + (error as Error).message;
      });
      return;
    }
    const params: MessagesParams = { limit: 30 };
    const method = source === 'linear' ? 'linear.listIssues' : 'jira.listIssues';
    controller.rpc.request(method, params).then((result: Object | null): void => {
      this.busy = false;
      this.rows = source === 'linear' ? parseLinearIssues(result) : parseJiraIssues(result);
    }, (error: Object): void => {
      this.busy = false;
      this.bannerText = (source === 'linear' ? 'Linear' : 'Jira') + ' 加载失败：' + (error as Error).message;
    });
  }

  /** 提示条重试：GitHub 且无仓库时连仓库列表一起重读，其它只重拉当前数据源。 */
  private retry(): void {
    if (this.busy) {
      return;
    }
    if (this.source === 'github' && this.repos.length === 0) {
      this.reload();
      return;
    }
    this.loadSource(this.source);
  }

  /** 空态「切换数据源」：按 GitHub → Linear → Jira 轮换到下一个源并拉取。 */
  private switchSource(): void {
    if (this.busy) {
      return;
    }
    let next: TaskSourceKey = TASK_SOURCES.length > 0 ? TASK_SOURCES[0].key : 'github';
    for (let i = 0; i < TASK_SOURCES.length; i++) {
      if (TASK_SOURCES[i].key === this.source) {
        next = TASK_SOURCES[(i + 1) % TASK_SOURCES.length].key;
        break;
      }
    }
    this.loadSource(next);
  }

  private sourceLabel(): string {
    for (let i = 0; i < TASK_SOURCES.length; i++) {
      if (TASK_SOURCES[i].key === this.source) {
        return TASK_SOURCES[i].label;
      }
    }
    return '任务源';
  }

  /** 仓库友好名：优先 repo.name；主机没给名字时退回路径末段目录名，再退回 id 前 8 位。 */
  private repoLabel(): string {
    if (this.repos.length === 0) {
      return '';
    }
    const repo = this.repos[0];
    if (repo.name.length > 0 && repo.name !== repo.id) {
      return repo.name;
    }
    const cleaned = repo.path.trim().replace(/[\\/]+$/, '');
    const slash = Math.max(cleaned.lastIndexOf('/'), cleaned.lastIndexOf('\\'));
    const dir = slash >= 0 ? cleaned.substring(slash + 1) : cleaned;
    if (dir.length > 0) {
      return dir;
    }
    return headId(repo.id);
  }

  private subtitle(): string {
    const parts: string[] = [this.sourceLabel()];
    if (this.source === 'github' && this.repos.length > 0) {
      const repo = this.repoLabel();
      if (repo.length > 0) {
        parts.push(repo);
      }
    }
    if (this.busy) {
      parts.push('正在加载');
    } else if (this.rows.length > 0) {
      parts.push(this.rows.length.toString() + ' 条工作项');
    } else {
      parts.push('未取到数据');
    }
    return parts.join(' · ');
  }

  private showSkeleton(): boolean {
    return this.busy && this.rows.length === 0;
  }

  private showEmpty(): boolean {
    return !this.busy && this.rows.length === 0;
  }

  private emptyTitle(): string {
    if (this.bannerText.length > 0) {
      return '这个任务源暂时没有内容';
    }
    if (this.source === 'github' && this.repos.length > 0) {
      return 'GitHub 上没有取到工作项';
    }
    return '这个任务源没有取到议题';
  }

  private emptyHint(): string {
    if (this.bannerText.length === 0 && this.source === 'github' && this.repos.length > 0) {
      return '确认已在桌面端为仓库配置 GitHub 凭据后重试';
    }
    return EMPTY_HINT;
  }

  build() {
    Column() {
      Row() {
        Row() {
          BrandMark({ markSize: 22 })
          Text('任务板')
            .fontSize(MobileType.pageTitle)
            .fontWeight(FontWeight.Bold)
            .fontColor(MobileColor.textPrimary)
            .margin({ left: MobileSpacing.sm })
        }
        .alignItems(VerticalAlign.Center)

        Blank()

        Stack() {
          if (this.busy) {
            LoadingProgress()
              .width(18)
              .height(18)
              .color(MobileColor.brandRed)
          } else {
            SymbolGlyph($r('sys.symbol.arrow_clockwise'))
              .fontSize(18)
              .fontColor([MobileColor.textSecondary])
          }
        }
        .width(36)
        .height(36)
        .onClick((): void => {
          if (!this.busy) {
            this.reload();
          }
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text(this.subtitle())
        .fontSize(MobileType.meta)
        .fontColor(MobileColor.textSecondary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .margin({ top: MobileSpacing.xs })

      Row() {
        ForEach(TASK_SOURCES, (item: TaskSourceDefView) => {
          Text(item.label)
            .layoutWeight(1)
            .textAlign(TextAlign.Center)
            .fontSize(MobileType.meta)
            .fontWeight(this.source === item.key ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.source === item.key ? MobileColor.brandRed : MobileColor.textSecondary)
            .padding({ top: MobileSpacing.xsm, bottom: MobileSpacing.xsm })
            .backgroundColor(this.source === item.key ? MobileColor.sheetGroup : Color.Transparent)
            .borderRadius(3)
            .onClick((): void => {
              if (!this.busy && this.source !== item.key) {
                this.loadSource(item.key);
              }
            })
        }, (item: TaskSourceDefView) => item.key)
      }
      .width('100%')
      .padding(2)
      .backgroundColor(MobileColor.bgRaised)
      .border({ width: 1, color: MobileColor.separator })
      .borderRadius(MobileRadii.control)
      .margin({ top: MobileSpacing.md })

      if (this.bannerText.length > 0) {
        Column() {
          NoticeBanner({
            text: this.bannerText,
            tone: 'amber',
            actionLabel: '重试',
            onAction: (): void => {
              this.retry();
            }
          })
        }
        .width('100%')
        .margin({ top: MobileSpacing.sm })
      }

      if (this.showSkeleton()) {
        Column() {
          SkeletonRows()
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ top: MobileSpacing.md })
      } else if (this.rows.length > 0) {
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
                .padding({ left: 14, right: 14, top: MobileSpacing.md, bottom: MobileSpacing.md })
                .border({ width: { bottom: index < this.rows.length - 1 ? 1 : 0 }, color: MobileColor.separator })
              }, (row: TaskItemRow) => row.id)
            }
            .width('100%')
            .backgroundColor(MobileColor.sheetGroup)
            .border({ width: 1, color: MobileColor.separator })
            .borderRadius(MobileRadii.surface)
          }
        }
        .width('100%')
        .layoutWeight(1)
        .margin({ top: MobileSpacing.md })
        .scrollBar(BarState.Off)
      } else if (this.showEmpty()) {
        Column() {
          EmptyState({
            title: this.emptyTitle(),
            hint: this.emptyHint(),
            actionLabel: '切换数据源',
            actionPrimary: false,
            onAction: (): void => {
              this.switchSource();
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
    .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.lg })
    .backgroundColor(MobileColor.groupedPage)
    .alignItems(HorizontalAlign.Start)
  }
}
