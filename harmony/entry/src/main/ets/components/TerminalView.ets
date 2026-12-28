/**
 * 终端页面组件（terminal page view）：展示 TerminalViewModel 的可见行，提供上下滑动手势回看、
 * 回到底部按钮、特殊按键栏与文本输入框。输入经视图模型编码后交给 inputSink：
 * 传入 sendClient 时由 terminal.send 发往主机并显示发送结果，否则只显示最近一次编码预览。
 */

import { TerminalViewModel } from '../common/terminal/terminal-view-model';
import {
  TerminalSendClient,
  TerminalSendOutcome
} from '../common/terminal/terminal-send-client';
import { TerminalRenderedRow, TerminalRun } from '../common/terminal/terminal-render';
import { TechTheme } from '../common/ui/tech-theme';

interface TerminalKeyItem {
  key: string;
  label: string;
}

const TERMINAL_KEY_ITEMS: TerminalKeyItem[] = [
  { key: 'escape', label: 'Esc' },
  { key: 'tab', label: 'Tab' },
  { key: 'shiftTab', label: 'Shift+Tab' },
  { key: 'ctrlC', label: 'Ctrl+C' },
  { key: 'ctrlD', label: 'Ctrl+D' },
  { key: 'ctrlL', label: 'Ctrl+L' },
  { key: 'up', label: '↑' },
  { key: 'down', label: '↓' },
  { key: 'left', label: '←' },
  { key: 'right', label: '→' },
  { key: 'home', label: 'Home' },
  { key: 'end', label: 'End' },
  { key: 'pageUp', label: 'PgUp' },
  { key: 'pageDown', label: 'PgDn' },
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
  @State private termBg: string = '#0b1220';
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
        Row()
          .width(8)
          .height(8)
          .borderRadius(4)
          .backgroundColor(TechTheme.dotRed)
        Row()
          .width(8)
          .height(8)
          .borderRadius(4)
          .backgroundColor(TechTheme.dotYellow)
          .margin({ left: 5 })
        Row()
          .width(8)
          .height(8)
          .borderRadius(4)
          .backgroundColor(TechTheme.dotGreen)
          .margin({ left: 5 })
        Text(this.title)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontFamily('monospace')
          .fontColor(TechTheme.inkText)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ left: 8 })
          .layoutWeight(1)
        Text(this.sizeLabel)
          .fontSize(10)
          .fontFamily('monospace')
          .fontColor(TechTheme.inkMuted)
          .margin({ left: 6 })
        Text('E2EE')
          .fontSize(10)
          .fontFamily('monospace')
          .fontColor(TechTheme.cyanText)
          .margin({ left: 8 })
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 9, bottom: 9 })
      .backgroundColor(TechTheme.inkBar)
      .border({ width: { bottom: 1 }, color: TechTheme.inkLine })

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
            .fontSize(11)
            .height(28)
            .backgroundColor(TechTheme.inkBar)
            .border({ width: 1, color: TechTheme.inkLine })
            .borderRadius(14)
            .fontColor(TechTheme.inkText)
            .margin({ right: 12, bottom: 12 })
            .onClick(() => {
              this.viewModel.scrollToBottom();
              this.refreshNow();
            })
        }
      }
      .width('100%')
      .layoutWeight(1)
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

      Row() {
        Text(this.statusText())
          .fontSize(10)
          .fontFamily('monospace')
          .fontColor(TechTheme.inkMuted)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 4, bottom: 4 })
      .backgroundColor(TechTheme.ink)

      Scroll() {
        Row() {
          ForEach(TERMINAL_KEY_ITEMS, (item: TerminalKeyItem) => {
            Button(item.label)
              .height(28)
              .fontSize(11)
              .fontFamily('monospace')
              .fontColor(TechTheme.inkText)
              .backgroundColor(TechTheme.inkBar)
              .border({ width: 1, color: TechTheme.inkLine })
              .borderRadius(8)
              .margin({ right: 6 })
              .onClick(() => {
                this.pressKey(item);
              })
          }, (item: TerminalKeyItem) => item.key)
        }
        .padding({ left: 10, right: 10 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .padding({ top: 4, bottom: 4 })
      .backgroundColor(TechTheme.ink)

      Row() {
        TextInput({ placeholder: '输入命令，回车或点发送', text: this.inputText })
          .layoutWeight(1)
          .height(40)
          .fontSize(13)
          .fontColor(TechTheme.inkText)
          .placeholderColor(TechTheme.inkDim)
          .backgroundColor(TechTheme.inkBar)
          .border({ width: 1, color: TechTheme.inkLine })
          .borderRadius(12)
          .caretColor(TechTheme.cyanText)
          .onChange((value: string) => {
            this.inputText = value;
          })
          .onSubmit(() => {
            this.submitInput();
          })
        Button('发送')
          .height(40)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor('#ffffff')
          .backgroundColor(TechTheme.accent)
          .borderRadius(12)
          .margin({ left: 8 })
          .onClick(() => {
            this.submitInput();
          })
      }
      .width('100%')
      .padding({ left: 10, right: 10, top: 4, bottom: 10 })
      .backgroundColor(TechTheme.ink)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(TechTheme.ink)
  }
}
