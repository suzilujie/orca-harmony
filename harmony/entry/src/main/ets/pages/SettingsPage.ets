/**
 * 设置页（settings page）：分组列表风格，顶部星标 + 标题 + 连接状态胶囊（与工作区页同款「在线 / 重连中 / 连接中 / 离线」）。
 * 主机卡展示连接方式 / 地址 / 设备令牌 / 主机公钥，值用等宽 12sp，地址去掉 ws:// 前缀仅展示 host:port；
 * 连接状态文案并入「重新连接」行右侧，错误改琥珀提示条带重试，未配对时显示居中空态卡。
 */

import { PairedHost } from '../common/store/pairing-store';
import { DirectConnectionState } from '../common/transport/direct-connection-supervisor';
import { MobileColor, MobileRadii, MobileSpacing, MobileType } from '../common/ui/mobile-theme';
import { CONTENT_MAX_WIDTH } from '../common/ui/breakpoints';
import { BrandMark } from '../components/BrandMark';
import { NoticeBanner } from '../components/StateViews';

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

  /** 展示层裁掉 ws:// 或 wss:// 前缀，只留 host:port；空地址给占位符。 */
  private displayEndpoint(endpoint: string): string {
    let host = endpoint.trim();
    if (host.indexOf('ws://') === 0) {
      host = host.substring(5);
    } else if (host.indexOf('wss://') === 0) {
      host = host.substring(6);
    }
    return host.length > 0 ? host : '—';
  }

  private statePillLabel(): string {
    if (this.connectionState === 'connected') {
      return '在线';
    }
    if (this.connectionState === 'waiting') {
      return '重连中';
    }
    if (this.connectionState === 'connecting') {
      return '连接中';
    }
    return '离线';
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
          Blank()
          Row() {
            Row()
              .width(6)
              .height(6)
              .borderRadius(MobileRadii.pill)
              .backgroundColor(this.stateColor())
              .margin({ right: MobileSpacing.xsm })
            Text(this.statePillLabel())
              .fontSize(MobileType.meta)
              .fontColor(MobileColor.textSecondary)
          }
          .padding({ left: MobileSpacing.sm, right: MobileSpacing.sm, top: MobileSpacing.xs, bottom: MobileSpacing.xs })
          .backgroundColor(MobileColor.sheetGroup)
          .border({ width: 1, color: MobileColor.separator })
          .borderRadius(MobileRadii.pill)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .margin({ bottom: MobileSpacing.lg })

        if (this.errorText.length > 0) {
          NoticeBanner({
            text: this.errorText,
            tone: 'amber',
            actionLabel: '重试',
            onAction: (): void => {
              this.onReconnect();
            }
          })
        }

        Text('主机')
          .fontSize(MobileType.sectionHeader)
          .fontWeight(FontWeight.Medium)
          .fontColor(MobileColor.textSecondary)
          .width('100%')
          .margin({
            top: this.errorText.length > 0 ? MobileSpacing.md : MobileSpacing.xs,
            bottom: MobileSpacing.sm,
            left: MobileSpacing.xs
          })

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
            .padding({ left: 14, right: 14, top: MobileSpacing.md, bottom: MobileSpacing.md })
            .border({ width: { bottom: 1 }, color: MobileColor.separator })

            Row() {
              Text('地址')
                .fontSize(MobileType.rowTitle)
                .fontColor(MobileColor.textPrimary)
                .layoutWeight(1)
              Text(this.displayEndpoint(this.host.endpoint))
                .fontFamily('monospace')
                .fontSize(MobileType.meta)
                .fontColor(MobileColor.textSecondary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({ maxWidth: '64%' })
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: MobileSpacing.md, bottom: MobileSpacing.md })
            .border({ width: { bottom: 1 }, color: MobileColor.separator })

            Row() {
              Text('设备令牌')
                .fontSize(MobileType.rowTitle)
                .fontColor(MobileColor.textPrimary)
                .layoutWeight(1)
              Text(this.maskToken(this.host.deviceToken))
                .fontFamily('monospace')
                .fontSize(MobileType.meta)
                .fontColor(MobileColor.textSecondary)
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: MobileSpacing.md, bottom: MobileSpacing.md })
            .border({ width: { bottom: 1 }, color: MobileColor.separator })

            Row() {
              Text('主机公钥')
                .fontSize(MobileType.rowTitle)
                .fontColor(MobileColor.textPrimary)
                .layoutWeight(1)
              Text(this.host.hostPublicKeyB64)
                .fontFamily('monospace')
                .fontSize(MobileType.meta)
                .fontColor(MobileColor.textSecondary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({ maxWidth: '60%' })
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: MobileSpacing.md, bottom: MobileSpacing.md })
          }
          .width('100%')
          .backgroundColor(MobileColor.sheetGroup)
          .border({ width: 1, color: MobileColor.separator })
          .borderRadius(MobileRadii.surface)
        } else {
          Column() {
            BrandMark({ markSize: 36 })
            Text('尚未配对主机')
              .fontSize(MobileType.rowTitle)
              .fontWeight(FontWeight.Medium)
              .fontColor(MobileColor.textPrimary)
              .margin({ top: MobileSpacing.md })
            Text('在配对页扫码或粘贴配对码连接桌面端')
              .fontSize(MobileType.meta)
              .fontColor(MobileColor.textSecondary)
              .textAlign(TextAlign.Center)
              .margin({ top: MobileSpacing.xs })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
          .padding({ left: MobileSpacing.lg, right: MobileSpacing.lg, top: MobileSpacing.xl, bottom: MobileSpacing.xl })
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
            if (this.connectionLabel.length > 0) {
              Text(this.connectionLabel)
                .fontSize(MobileType.meta)
                .fontColor(MobileColor.textSecondary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({ maxWidth: '55%' })
            }
            Text('›')
              .fontSize(MobileType.rowTitle)
              .fontColor(MobileColor.textMuted)
              .margin({ left: MobileSpacing.xs })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .padding({ left: 14, right: 14, top: MobileSpacing.md, bottom: MobileSpacing.md })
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
              .selectedColor(MobileColor.brandRed)
              .onChange((isOn: boolean): void => {
                if (isOn && !this.notificationsEnabled) {
                  this.onRequestNotifications();
                }
              })
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: MobileSpacing.xsm, bottom: MobileSpacing.xsm })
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
          .padding({ left: 14, right: 14, top: MobileSpacing.md, bottom: MobileSpacing.md })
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

        Text('版本 1.4.214 · 鸿蒙')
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
