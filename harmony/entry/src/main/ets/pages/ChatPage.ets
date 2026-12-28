/**
 * 聊天页（chat page）：打开一个智能体会话并订阅它的条目流，把消息、工具调用、审批与提问渲染出来；
 * 底部输入框发送消息，页头可停止当前回合，审批/提问条目直接点选项回复，被中断的回合可继续。
 * 视觉对齐官方移动端分组风格：页底分组底色，助手与工具用圆角卡片，用户消息靠右主题蓝气泡。
 */

import { abilityAccessCtrl, common } from '@kit.AbilityKit';
import { SessionController } from '../common/session/session-controller';
import { AgentChatClient } from '../common/agent/agent-chat-client';
import { ChatRow, PromptOptionRow, visibleRows } from '../common/agent/agent-session-protocol';
import { describeAgentSessionError } from '../common/agent/agent-session-error-text';
import { MobileColor, MobileRadii, MobileSpacing, MobileType } from '../common/ui/mobile-theme';
import { CONTENT_MAX_WIDTH } from '../common/ui/breakpoints';
import { SpeechInput } from '../common/speech/speech-input';

@Component
export struct ChatPage {
  controller: SessionController | null = null;
  @Prop @Watch('onSessionIdChange') sessionId: string = '';
  @Prop title: string = '';
  @Prop agent: string = '';
  @Prop embedded: boolean = false;
  onBack: () => void = () => {};
  @State private rows: ChatRow[] = [];
  @State private draft: string = '';
  @State private errorText: string = '';
  @State private statusText: string = '正在打开会话…';
  @State private busy: boolean = false;
  @State private turnRunning: boolean = false;
  @State private streamOpen: boolean = false;
  @State private expandedReasoning: string[] = [];
  @State private actionBusy: boolean = false;
  @State private followBottom: boolean = true;
  @State private listening: boolean = false;
  @State private speechBaseDraft: string = '';
  private client: AgentChatClient | null = null;
  private readonly speech: SpeechInput = new SpeechInput();
  private readonly listScroller: Scroller = new Scroller();
  private scrollScheduled: boolean = false;
  private scrollTimer: number = -1;

  aboutToAppear(): void {
    this.openClient();
  }

  aboutToDisappear(): void {
    this.clearScrollTimer();
    this.speech.dispose();
    this.closeClient();
  }

  private clearScrollTimer(): void {
    if (this.scrollTimer >= 0) {
      clearTimeout(this.scrollTimer);
      this.scrollTimer = -1;
    }
    this.scrollScheduled = false;
  }

  /** 下一拍滚到底部：只在用户仍处于跟随底部状态时生效 */
  private scheduleScrollToBottom(): void {
    if (!this.followBottom || this.scrollScheduled) {
      return;
    }
    this.scrollScheduled = true;
    this.scrollTimer = setTimeout((): void => {
      this.scrollTimer = -1;
      this.scrollScheduled = false;
      if (visibleRows(this.rows).length > 0) {
        this.listScroller.scrollEdge(Edge.Bottom);
      }
    }, 30);
  }

  private onListScrollIndex(end: number): void {
    const total = visibleRows(this.rows).length;
    this.followBottom = total === 0 || end >= total - 1;
  }

  /** 申请麦克风权限后开始语音输入；再次点击结束收音。 */
  private toggleVoice(): void {
    if (this.listening) {
      this.listening = false;
      this.speech.stop();
      this.statusText = '正在整理语音文字…';
      return;
    }
    if (this.busy || this.turnRunning) {
      return;
    }
    const context = getContext(this) as common.UIAbilityContext;
    abilityAccessCtrl.createAtManager().requestPermissionsFromUser(context, ['ohos.permission.MICROPHONE'])
      .then((result): void => {
      const granted = result.authResults.length > 0 && result.authResults[0] === 0;
      if (!granted) {
        this.statusText = '没有麦克风权限，无法语音输入';
        return;
      }
      this.speechBaseDraft = this.draft;
      this.listening = true;
      this.statusText = '正在听，再点一次结束…';
      this.speech.start({
        onPartial: (text: string): void => {
          this.draft = this.speechBaseDraft + text;
        },
        onFinal: (text: string): void => {
          this.draft = this.speechBaseDraft + text;
        },
        onDone: (): void => {
          this.listening = false;
          this.statusText = '';
        },
        onError: (message: string): void => {
          this.listening = false;
          this.statusText = '语音识别失败：' + message;
        }
      }).catch((error: Object): void => {
        this.listening = false;
        this.statusText = '语音识别启动失败：' + (error as Error).message;
      });
    }, (error: Object): void => {
      this.statusText = '申请麦克风权限失败：' + (error as Error).message;
    });
  }

  /** 宽屏双列下切换左侧会话时重新订阅：关闭旧客户端并清空视图状态。 */
  private onSessionIdChange(): void {
    this.speech.dispose();
    this.listening = false;
    this.closeClient();
    this.rows = [];
    this.draft = '';
    this.errorText = '';
    this.statusText = '正在打开会话…';
    this.busy = false;
    this.turnRunning = false;
    this.expandedReasoning = [];
    this.actionBusy = false;
    this.followBottom = true;
    this.clearScrollTimer();
    this.streamOpen = false;
    this.openClient();
  }

  private openClient(): void {
    const controller = this.controller;
    if (controller === null) {
      this.statusText = '未连接';
      return;
    }
    let holder: AgentChatClient | null = null;
    this.followBottom = true;
    const client = new AgentChatClient(controller.rpc, this.sessionId, {
      onUpdate: (): void => {
        const active = holder;
        if (active === null) {
          return;
        }
        this.rows = active.rows().slice();
        this.busy = active.isSending();
        this.turnRunning = active.isWorking();
        this.streamOpen = true;
        this.statusText = '';
        this.scheduleScrollToBottom();
      },
      onError: (message: string, refusalCode: string, refusalReason: string): void => {
        this.streamOpen = false;
        this.turnRunning = false;
        this.actionBusy = false;
        this.statusText = '';
        this.errorText = describeAgentSessionError(message, refusalCode, refusalReason);
      },
      onClosed: (): void => {
        this.streamOpen = false;
        this.turnRunning = false;
        this.actionBusy = false;
        this.statusText = '会话流已结束';
      }
    });
    holder = client;
    this.client = client;
    client.open();
  }

  private closeClient(): void {
    const client = this.client;
    this.client = null;
    if (client !== null) {
      client.close();
    }
  }

  /** 页头连接态：订阅打开或传输在线都算已连接，避免订阅被拒时误报「未连接」 */
  private connectedLabel(): string {
    if (this.streamOpen) {
      return '已连接';
    }
    const controller = this.controller;
    return controller !== null && controller.state() === 'connected' ? '已连接' : '未连接';
  }

  private canContinue(): boolean {
    return this.lastInterruptedTurnId().length > 0;
  }

  private lastInterruptedTurnId(): string {
    const rows = this.rows;
    for (let i = rows.length - 1; i >= 0; i--) {
      const row = rows[i];
      if (row.kind === 'turn' && row.state === 'interrupted') {
        return row.itemId;
      }
    }
    return '';
  }

  private isReasoningExpanded(itemId: string): boolean {
    return this.expandedReasoning.indexOf(itemId) >= 0;
  }

  private toggleReasoning(itemId: string): void {
    const next: string[] = [];
    let removed = false;
    for (let i = 0; i < this.expandedReasoning.length; i++) {
      const id = this.expandedReasoning[i];
      if (id === itemId) {
        removed = true;
      } else {
        next.push(id);
      }
    }
    if (!removed) {
      next.push(itemId);
    }
    this.expandedReasoning = next;
  }

  private sendMessage(): void {
    const text = this.draft.trim();
    const client = this.client;
    if (text.length === 0 || client === null || this.busy || this.turnRunning) {
      return;
    }
    this.draft = '';
    this.errorText = '';
    this.busy = true;
    this.followBottom = true;
    client.send(text).then((message: string): void => {
      this.busy = client.isSending();
      this.turnRunning = client.isWorking();
      if (message.length > 0) {
        this.errorText = message;
      }
    });
  }

  private stopTurn(): void {
    const client = this.client;
    if (client === null || !this.turnRunning) {
      return;
    }
    this.errorText = '';
    client.cancelTurn().then((message: string): void => {
      this.turnRunning = client.isWorking();
      if (message.length > 0) {
        this.errorText = message;
      }
    });
  }

  private answerOption(row: ChatRow, optionId: string): void {
    const client = this.client;
    if (client === null || this.actionBusy) {
      return;
    }
    this.errorText = '';
    this.actionBusy = true;
    const request = row.kind === 'approval'
      ? client.respondApproval(row, optionId)
      : client.respondQuestion(row, optionId);
    request.then((message: string): void => {
      this.actionBusy = false;
      if (message.length > 0) {
        this.errorText = message;
      }
    });
  }

  private continueTurn(): void {
    const client = this.client;
    if (client === null || this.actionBusy) {
      return;
    }
    const turnItemId = this.lastInterruptedTurnId();
    if (turnItemId.length === 0) {
      return;
    }
    this.errorText = '';
    this.actionBusy = true;
    this.followBottom = true;
    client.continueInterrupted(turnItemId).then((message: string): void => {
      this.actionBusy = false;
      if (message.length > 0) {
        this.errorText = message;
      }
    });
  }

  @Builder
  private promptCard(row: ChatRow) {
    Column() {
      Text(row.kind === 'approval' ? '需要你确认' : '智能体提问')
        .fontSize(MobileType.meta)
        .fontWeight(FontWeight.Medium)
        .fontColor(MobileColor.brandRed)
        .width('100%')
      Text(row.text)
        .fontSize(MobileType.rowSubtitle)
        .fontWeight(FontWeight.Medium)
        .fontColor(MobileColor.textPrimary)
        .width('100%')
        .margin({ top: MobileSpacing.xs })
      if (row.resolved) {
        Text(row.resolutionLabel)
          .fontSize(MobileType.meta)
          .fontColor(MobileColor.textMuted)
          .width('100%')
          .margin({ top: MobileSpacing.xs })
      } else if (row.options.length === 0) {
        Text(row.kind === 'approval'
          ? '该确认需要在电脑端处理'
          : '该提问包含多个问题、多选或自由输入，请在电脑端回答')
          .fontSize(MobileType.meta)
          .fontColor(MobileColor.textSecondary)
          .width('100%')
          .margin({ top: MobileSpacing.xs })
      } else {
        Column() {
          ForEach(row.options, (option: PromptOptionRow) => {
            Column() {
              Text(option.label.length > 0 ? option.label : option.id)
                .fontSize(MobileType.rowSubtitle)
                .fontWeight(FontWeight.Medium)
                .fontColor(MobileColor.accentBlue)
                .width('100%')
              if (option.description.length > 0) {
                Text(option.description)
                  .fontSize(MobileType.meta)
                  .fontColor(MobileColor.textSecondary)
                  .width('100%')
                  .margin({ top: MobileSpacing.xxs })
              }
            }
            .width('100%')
            .padding({ left: MobileSpacing.md, right: MobileSpacing.md, top: MobileSpacing.sm, bottom: MobileSpacing.sm })
            .backgroundColor(MobileColor.sheetGroup)
            .border({ width: 1, color: MobileColor.separator })
            .borderRadius(MobileRadii.control)
            .margin({ top: MobileSpacing.xs })
            .alignItems(HorizontalAlign.Start)
            .opacity(this.actionBusy ? 0.5 : 1)
            .onClick((): void => {
              this.answerOption(row, option.id);
            })
          }, (option: PromptOptionRow) => option.id)
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding(MobileSpacing.md)
    .backgroundColor(MobileColor.statusRedTint)
    .border({ width: { left: 3 }, color: MobileColor.brandRed })
    .borderRadius(MobileRadii.mark)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private rowView(row: ChatRow) {
    if (row.kind === 'user') {
      Row() {
        Text(row.text)
          .fontSize(MobileType.rowSubtitle)
          .fontColor(MobileColor.onAccent)
          .padding({ left: MobileSpacing.md, right: MobileSpacing.md, top: MobileSpacing.sm, bottom: MobileSpacing.sm })
          .backgroundColor(MobileColor.accentBlue)
          .borderRadius(MobileRadii.surface)
          .constraintSize({ maxWidth: '82%' })
      }
      .width('100%')
      .justifyContent(FlexAlign.End)
      .padding({ top: MobileSpacing.xs, bottom: MobileSpacing.xs })
    } else if (row.kind === 'assistant' || row.kind === 'other') {
      Text(row.text.length > 0 ? row.text : '（空消息）')
        .fontSize(MobileType.rowSubtitle)
        .fontColor(MobileColor.textPrimary)
        .width('100%')
        .padding(MobileSpacing.md)
        .backgroundColor(MobileColor.sheetGroup)
        .border({ width: 1, color: MobileColor.separator })
        .borderRadius(MobileRadii.surface)
        .margin({ top: MobileSpacing.xs, bottom: MobileSpacing.xs })
    } else if (row.kind === 'reasoning') {
      Column() {
        Row() {
          Text(row.state === 'running' ? '思考中' : '思考过程')
            .fontSize(MobileType.meta)
            .fontColor(MobileColor.textMuted)
          Blank()
          Text(this.isReasoningExpanded(row.itemId) ? '收起' : '展开')
            .fontSize(MobileType.meta)
            .fontColor(MobileColor.textSecondary)
        }
        .width('100%')
        if (this.isReasoningExpanded(row.itemId)) {
          Text(row.text)
            .fontSize(MobileType.meta)
            .fontColor(MobileColor.textSecondary)
            .width('100%')
            .margin({ top: MobileSpacing.xxs })
        }
      }
      .width('100%')
      .padding({ left: MobileSpacing.md, right: MobileSpacing.md, top: MobileSpacing.sm, bottom: MobileSpacing.sm })
      .backgroundColor(MobileColor.sheetGroup)
      .border({ width: 1, color: MobileColor.separator })
      .borderRadius(MobileRadii.surface)
      .margin({ top: MobileSpacing.xs, bottom: MobileSpacing.xs })
      .alignItems(HorizontalAlign.Start)
      .onClick((): void => {
        this.toggleReasoning(row.itemId);
      })
    } else if (row.kind === 'tool') {
      Text(row.text)
        .fontFamily('monospace')
        .fontSize(MobileType.meta)
        .fontColor(MobileColor.textSecondary)
        .width('100%')
        .padding(MobileSpacing.md)
        .backgroundColor(MobileColor.sheetGroup)
        .border({ width: 1, color: MobileColor.separator })
        .borderRadius(MobileRadii.surface)
        .margin({ top: MobileSpacing.xs, bottom: MobileSpacing.xs })
    } else if (row.kind === 'approval' || row.kind === 'question') {
      Column() {
        this.promptCard(row)
      }
      .width('100%')
      .margin({ top: MobileSpacing.xs, bottom: MobileSpacing.xs })
    } else if (row.kind === 'turn') {
      Row() {
        Text(row.text)
          .fontSize(MobileType.meta)
          .fontColor(MobileColor.textMuted)
        Blank()
        if (row.state === 'interrupted') {
          Text('继续')
            .fontSize(MobileType.meta)
            .fontColor(MobileColor.accentBlue)
            .opacity(this.actionBusy ? 0.5 : 1)
            .onClick((): void => {
              this.continueTurn();
            })
        }
      }
      .width('100%')
      .padding({ top: MobileSpacing.xs, bottom: MobileSpacing.xs })
    } else {
      Text(row.text)
        .fontSize(MobileType.meta)
        .fontColor(MobileColor.textMuted)
        .width('100%')
        .padding({ top: MobileSpacing.xs, bottom: MobileSpacing.xs })
    }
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
          Text(this.title.length > 0 ? this.title : '会话')
            .fontSize(MobileType.detailTitle)
            .fontWeight(FontWeight.Bold)
            .fontColor(MobileColor.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text((this.agent.length > 0 ? this.agent + ' · ' : '') + this.connectedLabel())
            .fontSize(MobileType.meta)
            .fontColor(MobileColor.textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .margin({ left: this.embedded ? 0 : MobileSpacing.xs })
        .layoutWeight(1)
        if (this.streamOpen && this.turnRunning) {
          Text('停止')
            .fontSize(MobileType.rowSubtitle)
            .fontColor(MobileColor.statusRed)
            .padding({ left: MobileSpacing.md, right: MobileSpacing.xs, top: MobileSpacing.sm, bottom: MobileSpacing.sm })
            .onClick((): void => {
              this.stopTurn();
            })
        }
      }
      .width('100%')
      .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.sm })

      if (this.statusText.length > 0) {
        Text(this.statusText)
          .fontSize(MobileType.footnote)
          .fontColor(MobileColor.textMuted)
          .width('100%')
          .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.sm })
      }

      if (this.errorText.length > 0) {
        Text(this.errorText)
          .fontSize(MobileType.footnote)
          .fontColor(MobileColor.statusAmberText)
          .width('100%')
          .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.sm })
      }

      List({ scroller: this.listScroller }) {
        ForEach(visibleRows(this.rows), (row: ChatRow) => {
          ListItem() {
            this.rowView(row)
          }
        }, (row: ChatRow) => row.itemId + ':' + row.revision.toString())
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.xs })
      .scrollBar(BarState.Off)
      .onScrollIndex((_start: number, end: number, _center: number): void => {
        this.onListScrollIndex(end);
      })

      Column() {
        Row() {
          TextInput({ placeholder: '输入指令', text: this.draft })
            .layoutWeight(1)
            .height(40)
            .fontSize(MobileType.rowSubtitle)
            .fontColor(MobileColor.textPrimary)
            .placeholderColor(MobileColor.textMuted)
            .backgroundColor(MobileColor.sheetGroup)
            .border({ width: 1, color: MobileColor.separator })
            .borderRadius(MobileRadii.control)
            .padding({ left: MobileSpacing.md, right: MobileSpacing.md })
            .caretColor(MobileColor.brandRed)
            .onChange((value: string): void => {
              this.draft = value;
            })
          Text(this.listening ? '停止' : '语音')
            .fontSize(MobileType.rowSubtitle)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.listening ? MobileColor.statusRed : MobileColor.accentBlue)
            .padding({ left: MobileSpacing.sm, right: MobileSpacing.xs, top: MobileSpacing.sm, bottom: MobileSpacing.sm })
            .margin({ left: MobileSpacing.xs })
            .onClick((): void => {
              this.toggleVoice();
            })
          Text(this.busy ? '发送中' : (this.turnRunning ? (this.streamOpen ? '停止' : '生成中') : '发送'))
            .fontSize(MobileType.rowSubtitle)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.streamOpen && this.turnRunning ? MobileColor.statusRed
              : (this.busy || this.turnRunning ? MobileColor.textMuted : MobileColor.onAccent))
            .padding({ left: MobileSpacing.md, right: MobileSpacing.md, top: MobileSpacing.sm, bottom: MobileSpacing.sm })
            .backgroundColor(this.busy || this.turnRunning ? MobileColor.bgRaised : MobileColor.accentBlue)
            .borderRadius(MobileRadii.control)
            .margin({ left: MobileSpacing.sm })
            .onClick((): void => {
              if (this.busy) {
                return;
              }
              if (this.turnRunning) {
                this.stopTurn();
                return;
              }
              this.sendMessage();
            })
        }
        .width('100%')
        .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.sm, bottom: MobileSpacing.sm })
        .backgroundColor(MobileColor.sheetGroup)
        .border({ width: { top: 1 }, color: MobileColor.separator })
      }
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .constraintSize({ maxWidth: CONTENT_MAX_WIDTH })
    .backgroundColor(MobileColor.groupedPage)
    .alignItems(HorizontalAlign.Start)
  }
}
