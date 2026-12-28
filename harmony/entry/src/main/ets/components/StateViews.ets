/**
 * 子页统一状态组件（state views）：骨架行、空态、提示条，对应设计稿 2.3 的四态规范。
 * - SkeletonRows：首次加载时 3 行灰块骨架卡，不用「正在加载…」文字；
 * - EmptyState：居中星标 + 标题 + 说明 + 可选主/次按钮；
 * - NoticeBanner：左侧 3px 色条 + tint 底提示条，tone 取 amber / red / green / neutral，右侧可选操作文字。
 */

import { MobileColor, MobileRadii, MobileSpacing, MobileType } from '../common/ui/mobile-theme';
import { BrandMark } from './BrandMark';

@Component
export struct SkeletonRows {
  @Builder
  private skeletonRow(divider: boolean) {
    Column() {
      Row() {
        Column() {
          Row()
            .width('52%')
            .height(13)
            .borderRadius(3)
            .backgroundColor(MobileColor.separator)
          Row()
            .width('34%')
            .height(10)
            .borderRadius(3)
            .backgroundColor(MobileColor.separator)
            .margin({ top: MobileSpacing.sm })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Row()
          .width(40)
          .height(11)
          .borderRadius(3)
          .backgroundColor(MobileColor.separator)
          .margin({ left: MobileSpacing.md })
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: MobileSpacing.md, bottom: MobileSpacing.md })

      if (divider) {
        Row()
          .width('100%')
          .height(1)
          .backgroundColor(MobileColor.separator)
      }
    }
    .width('100%')
  }

  build() {
    Column() {
      this.skeletonRow(true)
      this.skeletonRow(true)
      this.skeletonRow(false)
    }
    .width('100%')
    .backgroundColor(MobileColor.sheetGroup)
    .border({ width: 1, color: MobileColor.separator })
    .borderRadius(MobileRadii.surface)
  }
}

@Component
export struct EmptyState {
  @Prop title: string = '';
  @Prop hint: string = '';
  @Prop actionLabel: string = '';
  @Prop actionPrimary: boolean = true;
  onAction: () => void = () => {};

  build() {
    Column() {
      BrandMark({ markSize: 36 })
      Text(this.title)
        .fontSize(MobileType.rowTitle)
        .fontWeight(FontWeight.Medium)
        .fontColor(MobileColor.textPrimary)
        .textAlign(TextAlign.Center)
        .margin({ top: MobileSpacing.md })
      if (this.hint.length > 0) {
        Text(this.hint)
          .fontSize(MobileType.meta)
          .fontColor(MobileColor.textSecondary)
          .textAlign(TextAlign.Center)
          .margin({ top: MobileSpacing.xs })
      }
      if (this.actionLabel.length > 0) {
        Text(this.actionLabel)
          .fontSize(MobileType.footnote)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.actionPrimary ? MobileColor.onAccent : MobileColor.textPrimary)
          .padding({ left: MobileSpacing.lg, right: MobileSpacing.lg, top: MobileSpacing.sm, bottom: MobileSpacing.sm })
          .backgroundColor(this.actionPrimary ? MobileColor.createActionFill : MobileColor.sheetGroup)
          .border({ width: this.actionPrimary ? 0 : 1, color: MobileColor.separator })
          .borderRadius(MobileRadii.control)
          .margin({ top: MobileSpacing.lg })
          .onClick((): void => {
            this.onAction();
          })
      }
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .padding({ top: MobileSpacing.xl, bottom: MobileSpacing.xl })
  }
}

@Component
export struct NoticeBanner {
  @Prop text: string = '';
  @Prop tone: string = 'amber';
  @Prop actionLabel: string = '';
  onAction: () => void = () => {};

  private textColor(): Resource {
    if (this.tone === 'red') {
      return MobileColor.statusRed;
    }
    if (this.tone === 'green') {
      return MobileColor.statusGreen;
    }
    if (this.tone === 'neutral') {
      return MobileColor.textSecondary;
    }
    return MobileColor.statusAmberText;
  }

  private bgColor(): Resource {
    if (this.tone === 'red') {
      return MobileColor.statusRedTint;
    }
    if (this.tone === 'green') {
      return MobileColor.statusGreenTint;
    }
    if (this.tone === 'neutral') {
      return MobileColor.bgRaised;
    }
    return MobileColor.statusAmberTint;
  }

  build() {
    Row() {
      Text(this.text)
        .fontSize(MobileType.meta)
        .fontColor(this.textColor())
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      if (this.actionLabel.length > 0) {
        Text(this.actionLabel)
          .fontSize(MobileType.meta)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.textColor())
          .padding({ left: MobileSpacing.md, top: MobileSpacing.xs, bottom: MobileSpacing.xs })
          .onClick((): void => {
            this.onAction();
          })
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({ left: MobileSpacing.md, right: MobileSpacing.md, top: MobileSpacing.sm, bottom: MobileSpacing.sm })
    .backgroundColor(this.bgColor())
    .border({ width: { left: 3 }, color: this.textColor() })
    .borderRadius(MobileRadii.mark)
  }
}
