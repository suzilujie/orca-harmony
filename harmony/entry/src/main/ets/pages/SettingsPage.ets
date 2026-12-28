/**
 * 设置页（settings page）：对齐官方移动端的分组列表风格（grouped inset list）。
 * 浅/深色跟随系统，页面底用分组底色，分组卡片白/深灰圆角 16，行高按 16 号标题 + 14 号值排版。
 */

import { PairedHost } from '../common/store/pairing-store';
import { DirectConnectionState } from '../common/transport/direct-connection-supervisor';
import { MobileColor, MobileRadii, MobileSpacing, MobileType } from '../common/ui/mobile-theme';
import { CONTENT_MAX_WIDTH } from '../common/ui/breakpoints';
import { BrandMark } from '../components/BrandMark';

@Component
export struct SettingsPage {
  host: PairedHost | null = null;
  @Prop connectionLabel: string = '';
  @Prop connectionState: DirectConnectionState = 'idle';
  @Prop notificationsEnabled: boolean = false;
  @Prop errorText: string = '';
  onReconnect: () => void = () => {};
  onRequestNotifications: () => void = () => {};
  onUnpair: () => void = () => {};
  onOpenAutomations: () => void = () => {};

  private maskToken(token: string): string {
    if (token.length <= 8) {
      return '••••';
    }
    return token.substring(0, 4) + '…' + token.substring(token.length - 4);
  }

  private stateTitle(): string {
    if (this.connectionState === 'connected') {
      return '已连接';
    }
    if (this.connectionState === 'waiting') {
      return '等待重连';
    }
    if (this.connectionState === 'connecting') {
      return '正在连接';
    }
    if (this.connectionState === 'stopped') {
      return '已停止';
    }
    return '未连接';
  }

  private stateColor(): Resource {
    if (this.connectionState === 'connected') {
      return MobileColor.statusGreen;
    }
    if (this.connectionState === 'waiting') {
      return MobileColor.statusAmber;
    }
    if (this.connectionState === 'connecting') {
      return MobileColor.accentBlue;
    }
    return MobileColor.textMuted;
  }

  build() {
    Scroll() {
      Column() {
        Row() {
          BrandMark({ markSize: 22 })
          Text('设置')
            .fontSize(MobileType.pageTitle)
            .fontWeight(FontWeight.Bold)
            .fontColor(MobileColor.textPrimary)
            .margin({ left: MobileSpacing.sm })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .margin({ bottom: MobileSpacing.lg })

        Row() {
          Row()
            .width(6)
            .height(6)
            .borderRadius(MobileRadii.pill)
            .backgroundColor(this.stateColor())
            .margin({ right: MobileSpacing.sm })
          Column() {
            Text(this.stateTitle())
              .fontSize(MobileType.rowTitle)
              .fontColor(MobileColor.textPrimary)
            Text(this.connectionLabel)
              .fontSize(MobileType.meta)
              .fontColor(MobileColor.textSecondary)
              .margin({ top: MobileSpacing.xxs })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Text('端到端加密')
            .fontSize(MobileType.badge)
            .fontColor(MobileColor.brandRed)
            .padding({ left: MobileSpacing.sm, right: MobileSpacing.sm, top: MobileSpacing.xxs, bottom: MobileSpacing.xxs })
            .border({ width: 1, color: MobileColor.brandRed })
            .borderRadius(MobileRadii.pill)
        }
        .width('100%')
        .padding({ left: MobileSpacing.lg, right: MobileSpacing.lg, top: MobileSpacing.md, bottom: MobileSpacing.md })
        .backgroundColor(MobileColor.sheetGroup)
        .border({ width: 1, color: MobileColor.separator })
        .borderRadius(MobileRadii.surface)

        if (this.errorText.length > 0) {
          Text(this.errorText)
            .fontSize(MobileType.footnote)
            .fontColor(MobileColor.statusAmberText)
            .width('100%')
            .padding({ left: MobileSpacing.lg, right: MobileSpacing.lg, top: MobileSpacing.sm, bottom: MobileSpacing.sm })
            .margin({ top: MobileSpacing.sm })
        }

        Text('主机')
          .fontSize(MobileType.sectionHeader)
          .fontWeight(FontWeight.Medium)
          .fontColor(MobileColor.textSecondary)
          .width('100%')
          .margin({ top: MobileSpacing.xl, bottom: MobileSpacing.sm, left: MobileSpacing.xs })

        if (this.host !== null) {
          Column() {
            Row() {
              Text('连接方式')
                .fontSize(MobileType.rowTitle)
                .fontColor(MobileColor.textPrimary)
                .layoutWeight(1)
              Text(this.host.relay !== undefined ? '云端中继' : '局域网直连')
                .fontSize(MobileType.rowSubtitle)
                .fontColor(MobileColor.textSecondary)
            }
            .width('100%')
            .padding({ left: MobileSpacing.lg, right: MobileSpacing.lg, top: MobileSpacing.md, bottom: MobileSpacing.md })
            .border({ width: { bottom: 1 }, color: MobileColor.separator })

            Row() {
              Text('地址')
                .fontSize(MobileType.rowTitle)
                .fontColor(MobileColor.textPrimary)
                .layoutWeight(1)
              Text(this.host.endpoint)
                .fontSize(MobileType.rowSubtitle)
                .fontColor(MobileColor.textSecondary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({ maxWidth: '64%' })
            }
            .width('100%')
            .padding({ left: MobileSpacing.lg, right: MobileSpacing.lg, top: MobileSpacing.md, bottom: MobileSpacing.md })
            .border({ width: { bottom: 1 }, color: MobileColor.separator })

            Row() {
              Text('设备令牌')
                .fontSize(MobileType.rowTitle)
                .fontColor(MobileColor.textPrimary)
                .layoutWeight(1)
              Text(this.maskToken(this.host.deviceToken))
                .fontSize(MobileType.rowSubtitle)
                .fontColor(MobileColor.textSecondary)
            }
            .width('100%')
            .padding({ left: MobileSpacing.lg, right: MobileSpacing.lg, top: MobileSpacing.md, bottom: MobileSpacing.md })
            .border({ width: { bottom: 1 }, color: MobileColor.separator })

            Row() {
              Text('主机公钥')
                .fontSize(MobileType.rowTitle)
                .fontColor(MobileColor.textPrimary)
                .layoutWeight(1)
              Text(this.host.hostPublicKeyB64)
                .fontSize(MobileType.meta)
                .fontColor(MobileColor.textSecondary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({ maxWidth: '60%' })
            }
            .width('100%')
            .padding({ left: MobileSpacing.lg, right: MobileSpacing.lg, top: MobileSpacing.md, bottom: MobileSpacing.md })
          }
          .width('100%')
          .backgroundColor(MobileColor.sheetGroup)
          .border({ width: 1, color: MobileColor.separator })
          .borderRadius(MobileRadii.surface)
        } else {
          Text('尚未配对主机')
            .fontSize(MobileType.rowTitle)
            .fontColor(MobileColor.textMuted)
            .width('100%')
            .padding(MobileSpacing.lg)
            .backgroundColor(MobileColor.sheetGroup)
            .border({ width: 1, color: MobileColor.separator })
            .borderRadius(MobileRadii.surface)
        }

        Text('连接与通知')
          .fontSize(MobileType.sectionHeader)
          .fontWeight(FontWeight.Medium)
          .fontColor(MobileColor.textSecondary)
          .width('100%')
          .margin({ top: MobileSpacing.xl, bottom: MobileSpacing.sm, left: MobileSpacing.xs })

        Column() {
          Row() {
            Text('重新连接')
              .fontSize(MobileType.rowTitle)
              .fontColor(MobileColor.textPrimary)
              .layoutWeight(1)
            Text('›')
              .fontSize(MobileType.rowTitle)
              .fontColor(MobileColor.textMuted)
          }
          .width('100%')
          .padding({ left: MobileSpacing.lg, right: MobileSpacing.lg, top: MobileSpacing.md, bottom: MobileSpacing.md })
          .border({ width: { bottom: 1 }, color: MobileColor.separator })
          .onClick((): void => {
            this.onReconnect();
          })

          Row() {
            Text('新消息通知')
              .fontSize(MobileType.rowTitle)
              .fontColor(MobileColor.textPrimary)
              .layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.notificationsEnabled })
              .selectedColor(MobileColor.accentBlue)
              .onChange((isOn: boolean): void => {
                if (isOn && !this.notificationsEnabled) {
                  this.onRequestNotifications();
                }
              })
          }
          .width('100%')
          .padding({ left: MobileSpacing.lg, right: MobileSpacing.lg, top: MobileSpacing.xsm, bottom: MobileSpacing.xsm })
        }
        .width('100%')
        .backgroundColor(MobileColor.sheetGroup)
        .border({ width: 1, color: MobileColor.separator })
        .borderRadius(MobileRadii.surface)

        Text('更多')
          .fontSize(MobileType.sectionHeader)
          .fontWeight(FontWeight.Medium)
          .fontColor(MobileColor.textSecondary)
          .width('100%')
          .margin({ top: MobileSpacing.xl, bottom: MobileSpacing.sm, left: MobileSpacing.xs })

        Column() {
          Row() {
            Text('自动任务')
              .fontSize(MobileType.rowTitle)
              .fontColor(MobileColor.textPrimary)
              .layoutWeight(1)
            Text('›')
              .fontSize(MobileType.rowTitle)
              .fontColor(MobileColor.textMuted)
          }
          .width('100%')
          .padding({ left: MobileSpacing.lg, right: MobileSpacing.lg, top: MobileSpacing.md, bottom: MobileSpacing.md })
          .onClick((): void => {
            this.onOpenAutomations();
          })
        }
        .width('100%')
        .backgroundColor(MobileColor.sheetGroup)
        .border({ width: 1, color: MobileColor.separator })
        .borderRadius(MobileRadii.surface)

        Row() {
          Text('撤销配对')
            .fontSize(MobileType.buttonCompact)
            .fontWeight(FontWeight.Medium)
            .fontColor(MobileColor.brandRed)
            .textAlign(TextAlign.Center)
        }
        .width('100%')
        .height(44)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(MobileColor.sheetGroup)
        .border({ width: 1, color: MobileColor.brandRed })
        .borderRadius(MobileRadii.control)
        .margin({ top: MobileSpacing.lgx })
        .onClick((): void => {
          this.onUnpair();
        })

        Text('版本 1.4.214 · 鸿蒙原生 · 自主可控')
          .fontSize(MobileType.meta)
          .fontColor(MobileColor.textMuted)
          .width('100%')
          .textAlign(TextAlign.Center)
          .margin({ top: MobileSpacing.lg })
      }
      .width('100%')
      .padding({ left: MobileSpacing.screenInset, right: MobileSpacing.screenInset, top: MobileSpacing.lg, bottom: MobileSpacing.lg })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .constraintSize({ maxWidth: CONTENT_MAX_WIDTH })
    .backgroundColor(MobileColor.groupedPage)
    .scrollBar(BarState.Off)
    .align(Alignment.TopStart)
  }
}
