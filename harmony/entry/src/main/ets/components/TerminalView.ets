/**
 * 终端页面组件（terminal page view）：展示 TerminalViewModel 的可见行，提供上下滑动手势回看、
 * 回到底部按钮、特殊按键栏与文本输入框。输入经视图模型编码后交给 inputSink：
 * 传入 sendClient 时由 terminal.send 发往主机并显示发送结果，否则只显示最近一次编码预览。
 * 视觉为扁平方案 A：画布保持固定深灰，画布外框、按键与输入栏用浅色主题令牌。
 */

import { TerminalViewModel } from '../common/terminal/terminal-view-model';
import {
  TerminalSendClient,
  TerminalSendOutcome
} from '../common/terminal/terminal-send-client';
import { TerminalRenderedRow, TerminalRun } from '../common/terminal/terminal-render';
import { MobileColor, MobileRadii, MobileSpacing, MobileType } from '../common/ui/mobile-theme';

interface TerminalKeyItem {
  key: string;
  label: string;
}

const TERMINAL_KEY_ITEMS: TerminalKeyItem[] = [
  { key: 'escape', label: '退出' },
  { key: 'tab', label: '制表' },
  { key: 'shiftTab', label: '反向制表' },
  { key: 'ctrlC', label: '中断' },
  { key: 'ctrlD', label: '结束' },
  { key: 'ctrlL', label: '清屏' },
  { key: 'up', label: '↑' },
  { key: 'down', label: '↓' },
  { key: 'left', label: '←' },
  { key: 'right', label: '→' },
  { key: 'home', label: '行首' },
  { key: 'end', label: '行尾' },
  { key: 'pageUp', label: '上页' },
  { key: 'pageDown', label: '下页' },
  { key: 'backspace', label: '⌫' }
];

@Component
export struct TerminalView {
  viewModel: TerminalViewModel = new TerminalViewModel();
  sendClient: TerminalSendClient | null = null;
  @State private rows: TerminalRenderedRow[] = [];
  @State private sendNote: string = '';
  @State private title: string = '终端';
  @State private sizeLabel: string = '';
  @State private fontSize: number = 13;
  @State private rowHeight: number = 18;
  @State private inputText: string = '';
  @State private lastInputPreview: string = '';
  @State private inputCount: number = 0;
  @State private atBottom: boolean = true;
  @State private termBg: string = '#15181c';
  private refreshTimer: number = -1;
  private panLastY: number = 0;
  private panAccum: number = 0;

  aboutToAppear(): void {
    this.termBg = this.viewModel.getTheme().bg;
    this.viewModel.setRenderListener(() => {
      this.scheduleRefresh();
    });
    const client = this.sendClient;
    if (client !== null) {
      this.viewModel.setInputSink((data: string): void => {
        client.sendText(data).then((outcome: TerminalSendOutcome): void => {
          this.sendNote = outcome.accepted
            ? '已发送 ' + outcome.bytesWritten.toString() + ' 字节'
            : '主机未写入' + (outcome.refusedReason !== null ? '（' + outcome.refusedReason + '）' : '');
          this.refreshNow();
        }, (error: Object): void => {
          const asError = error as Error;
          this.sendNote = '发送失败：' + asError.message;
          this.refreshNow();
        });
      });
    }
    this.refreshNow();
  }

  private statusText(): string {
    if (this.sendNote.length > 0) {
      return this.sendNote;
    }
    if (this.lastInputPreview.length > 0) {
      return '已编码 ' + this.inputCount.toString() + ' 次 · ' + this.lastInputPreview;
    }
    return this.sendClient !== null
      ? '输入经 terminal.send 发送'
      : '未接入主机 · 输入先编码，发送待接 terminal.send';
  }

  aboutToDisappear(): void {
    this.viewModel.setRenderListener(null);
    if (this.refreshTimer !== -1) {
      clearTimeout(this.refreshTimer);
      this.refreshTimer = -1;
    }
  }

  private scheduleRefresh(): void {
    if (this.refreshTimer !== -1) {
      return;
    }
    this.refreshTimer = setTimeout(() => {
      this.refreshTimer = -1;
      this.refreshNow();
    }, 16);
  }

  private refreshNow(): void {
    this.rows = this.viewModel.getVisibleRows();
    this.title = this.viewModel.getTitle();
    this.sizeLabel = this.viewModel.getCols().toString() + '×' + this.viewModel.getRows().toString();
    this.atBottom = this.viewModel.isAtBottom();
    this.lastInputPreview = this.viewModel.getLastInputPreview();
    this.inputCount = this.viewModel.getInputEventCount();
  }

  private submitInput(): void {
    const text = this.inputText;
    this.inputText = '';
    this.viewModel.sendSubmit(text);
    this.refreshNow();
  }

  private pressKey(item: TerminalKeyItem): void {
    if (item.key.startsWith('ctrl')) {
      this.viewModel.sendControlKey(item.key);
    } else {
      this.viewModel.sendSpecialKey(item.key);
    }
    this.refreshNow();
  }

  private updateLayout(width: number, height: number): void {
    if (!Number.isFinite(width) || !Number.isFinite(height) || width <= 0 || height <= 0) {
      return;
    }
    const cols = Math.max(1, this.viewModel.getCols());
    const cellWidth = width / cols;
    const nextFont = Math.max(9, Math.min(16, Math.floor(cellWidth * 1.55)));
    const nextRowHeight = Math.max(nextFont + 4, Math.round(nextFont * 1.35));
    this.fontSize = nextFont;
    this.rowHeight = nextRowHeight;
    this.viewModel.setViewportRows(Math.max(1, Math.floor(height / nextRowHeight)));
    this.refreshNow();
  }

  build() {
    Column() {
      Row() {
        Text(this.title.length > 0 ? this.title : '终端')
          .fontSize(MobileType.meta)
          .fontWeight(FontWeight.Medium)
          .fontColor(MobileColor.textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text(this.sizeLabel)
          .fontSize(MobileType.badge)
          .fontColor(MobileColor.textMuted)
          .margin({ left: MobileSpacing.xsm })
        Text('已加密')
          .fontSize(MobileType.badge)
          .fontColor(MobileColor.brandRed)
          .margin({ left: MobileSpacing.sm })
      }
      .width('100%')
      .padding({ left: MobileSpacing.md, right: MobileSpacing.md, top: MobileSpacing.sm, bottom: MobileSpacing.sm })
      .backgroundColor(MobileColor.sheetGroup)
      .border({ width: { bottom: 1 }, color: MobileColor.separator })

      Column() {
        Stack({ alignContent: Alignment.BottomEnd }) {
          Column() {
            ForEach(this.rows, (row: TerminalRenderedRow) => {
              Row() {
                ForEach(row.runs, (run: TerminalRun) => {
                  Text(run.text)
                    .fontFamily('monospace')
                    .fontSize(this.fontSize)
                    .fontColor(run.fg)
                    .backgroundColor(run.bg)
                    .fontWeight(run.bold ? FontWeight.Bold : FontWeight.Normal)
                    .fontStyle(run.italic ? FontStyle.Italic : FontStyle.Normal)
                    .decoration({
                      type: run.strikethrough
                        ? TextDecorationType.LineThrough
                        : (run.underline ? TextDecorationType.Underline : TextDecorationType.None)
                    })
                    .maxLines(1)
                })
              }
              .width('100%')
              .height(this.rowHeight)
              .backgroundColor(this.termBg)
            }, (row: TerminalRenderedRow) => row.key)
          }
          .width('100%')
          .height('100%')
          .alignItems(HorizontalAlign.Start)
          .backgroundColor(this.termBg)

          if (!this.atBottom) {
            Button('回到底部')
              .fontSize(MobileType.badge)
              .height(28)
              .backgroundColor(MobileColor.sheetGroup)
              .border({ width: 1, color: MobileColor.separator })
              .borderRadius(MobileRadii.control)
              .fontColor(MobileColor.textSecondary)
              .margin({ right: MobileSpacing.md, bottom: MobileSpacing.md })
              .onClick(() => {
                this.viewModel.scrollToBottom();
                this.refreshNow();
              })
          }
        }
        .width('100%')
        .height('100%')
        .borderRadius(MobileRadii.control)
        .clip(true)
        .onAreaChange((oldArea: Area, newArea: Area) => {
          this.updateLayout(Number(newArea.width), Number(newArea.height));
        })
        .gesture(
          PanGesture({ direction: PanDirection.Vertical })
            .onActionStart((event: GestureEvent) => {
              this.panLastY = event.offsetY;
              this.panAccum = 0;
            })
            .onActionUpdate((event: GestureEvent) => {
              const deltaY = event.offsetY - this.panLastY;
              this.panLastY = event.offsetY;
              this.panAccum += deltaY;
              const lines = Math.trunc(this.panAccum / this.rowHeight);
              if (lines !== 0) {
                this.panAccum -= lines * this.rowHeight;
                this.viewModel.scrollBy(lines);
                this.refreshNow();
              }
            })
        )
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: MobileSpacing.md, right: MobileSpacing.md, top: MobileSpacing.md, bottom: MobileSpacing.xs })

      Row() {
        Text(this.statusText())
          .fontSize(MobileType.badge)
          .fontColor(MobileColor.textMuted)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')
      .padding({ left: MobileSpacing.md, right: MobileSpacing.md, top: 2, bottom: MobileSpacing.xs })

      Scroll() {
        Row() {
          ForEach(TERMINAL_KEY_ITEMS, (item: TerminalKeyItem) => {
            Button(item.label)
              .height(30)
              .fontSize(MobileType.badge)
              .fontColor(MobileColor.textSecondary)
              .backgroundColor(MobileColor.sheetGroup)
              .border({ width: 1, color: MobileColor.separator })
              .borderRadius(MobileRadii.control)
              .margin({ right: MobileSpacing.xsm })
              .onClick(() => {
                this.pressKey(item);
              })
          }, (item: TerminalKeyItem) => item.key)
        }
        .padding({ left: MobileSpacing.md, right: MobileSpacing.md })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .padding({ top: MobileSpacing.xs, bottom: MobileSpacing.xs })

      Row() {
        TextInput({ placeholder: '输入命令，回车发送', text: this.inputText })
          .layoutWeight(1)
          .height(38)
          .fontSize(MobileType.rowSubtitle)
          .fontColor(MobileColor.textPrimary)
          .placeholderColor(MobileColor.textMuted)
          .backgroundColor(MobileColor.sheetGroup)
          .border({ width: 1, color: MobileColor.separator })
          .borderRadius(MobileRadii.control)
          .caretColor(MobileColor.brandRed)
          .onChange((value: string) => {
            this.inputText = value;
          })
          .onSubmit(() => {
            this.submitInput();
          })
        Button('发送')
          .height(38)
          .fontSize(MobileType.rowSubtitle)
          .fontWeight(FontWeight.Medium)
          .fontColor(MobileColor.onAccent)
          .backgroundColor(MobileColor.accentBlue)
          .borderRadius(MobileRadii.control)
          .margin({ left: MobileSpacing.sm })
          .onClick(() => {
            this.submitInput();
          })
      }
      .width('100%')
      .padding({ left: MobileSpacing.md, right: MobileSpacing.md, top: MobileSpacing.xs, bottom: MobileSpacing.md })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(MobileColor.sheetGroup)
  }
}
