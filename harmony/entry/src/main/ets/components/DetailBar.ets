/**
 * 子页顶栏（detail bar）：返回图标 + 标题/副标题 + 最多一个主操作 + 可选的次级按钮 / 危险文字 / 刷新图标按钮。
 * 规范来自子页统一设计稿 2.1：返回与刷新用中性色，主操作红底白字紧凑按钮，危险操作仅文字形式。
 */

import { MobileColor, MobileRadii, MobileSpacing, MobileType } from '../common/ui/mobile-theme';

@Component
export struct DetailBar {
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop showBack: boolean = true;
  @Prop primaryText: string = '';
  @Prop primaryEnabled: boolean = true;
  @Prop secondaryText: string = '';
  @Prop refreshable: boolean = false;
  @Prop refreshing: boolean = false;
  @Prop refreshEnabled: boolean = true;
  @Prop dangerText: string = '';
  onBack: () => void = () => {};
  onPrimary: () => void = () => {};
  onSecondary: () => void = () => {};
  onRefresh: () => void = () => {};
  onDanger: () => void = () => {};

  build() {
    Row() {
      if (this.showBack) {
        Row() {
          Text('‹')
            .fontSize(24)
            .fontColor(MobileColor.textPrimary)
            .includeFontPadding(false)
        }
        .width(36)
        .height(36)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .onClick((): void => {
          this.onBack();
        })
      }
      Column() {
        Text(this.title)
          .fontSize(MobileType.detailTitle)
          .fontWeight(FontWeight.Bold)
          .fontColor(MobileColor.textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.subtitle.length > 0) {
          Text(this.subtitle)
            .fontSize(MobileType.meta)
            .fontColor(MobileColor.textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ top: 1 })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.secondaryText.length > 0) {
        Row() {
          Text(this.secondaryText)
            .fontSize(MobileType.buttonCompact)
            .fontWeight(FontWeight.Medium)
            .fontColor(MobileColor.textPrimary)
        }
        .width(92)
        .height(36)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .backgroundColor(MobileColor.sheetGroup)
        .border({ width: 1, color: MobileColor.separator })
        .borderRadius(MobileRadii.control)
        .margin({ left: MobileSpacing.sm })
        .onClick((): void => {
          this.onSecondary();
        })
      }

      if (this.primaryText.length > 0) {
        Row() {
          Text(this.primaryText)
            .fontSize(MobileType.buttonCompact)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.primaryEnabled ? MobileColor.onAccent : MobileColor.textMuted)
        }
        .height(36)
        .padding({ left: MobileSpacing.md, right: MobileSpacing.md })
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .backgroundColor(this.primaryEnabled ? MobileColor.brandRed : MobileColor.bgRaised)
        .borderRadius(MobileRadii.control)
        .margin({ left: MobileSpacing.sm })
        .onClick((): void => {
          if (this.primaryEnabled) {
            this.onPrimary();
          }
        })
      }

      if (this.dangerText.length > 0) {
        Text(this.dangerText)
          .fontSize(MobileType.buttonCompact)
          .fontWeight(FontWeight.Medium)
          .fontColor(MobileColor.statusRed)
          .padding({ left: MobileSpacing.sm, right: MobileSpacing.sm, top: MobileSpacing.sm, bottom: MobileSpacing.sm })
          .margin({ left: MobileSpacing.xs })
          .onClick((): void => {
            this.onDanger();
          })
      }

      if (this.refreshable) {
        Stack() {
          if (this.refreshing) {
            LoadingProgress()
              .width(18)
              .height(18)
              .color(MobileColor.brandRed)
          } else {
            SymbolGlyph($r('sys.symbol.arrow_clockwise'))
              .fontSize(18)
              .fontColor([this.refreshEnabled ? MobileColor.textSecondary : MobileColor.textMuted])
          }
        }
        .width(36)
        .height(36)
        .margin({ left: MobileSpacing.xs })
        .onClick((): void => {
          if (this.refreshEnabled && !this.refreshing) {
            this.onRefresh();
          }
        })
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({
      left: this.showBack ? MobileSpacing.sm : MobileSpacing.screenInset,
      right: MobileSpacing.sm,
      top: MobileSpacing.xsm,
      bottom: MobileSpacing.xs
    })
    .backgroundColor(MobileColor.groupedPage)
  }
}
