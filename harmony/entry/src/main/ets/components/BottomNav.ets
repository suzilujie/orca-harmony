/**
 * 底部标签栏（bottom tab bar）：扁平方案 A。
 * 白底加顶部 1px 分割线，五个中文标签配系统线性图标，当前项用中国红，其余为弱化文字色；
 * 无渐变与悬浮胶囊。终端页与配对页不显示。
 */

import { MobileColor, MobileSpacing, MobileType } from '../common/ui/mobile-theme';

export interface NavItem {
  key: string;
  label: string;
  symbol: Resource;
}

export const NAV_ITEMS: NavItem[] = [
  { key: 'workspaces', label: '工作区', symbol: $r('sys.symbol.square_grid_2x2') },
  { key: 'terminals', label: '终端', symbol: $r('sys.symbol.code') },
  { key: 'diff', label: '改动', symbol: $r('sys.symbol.arrow_left_arrow_right') },
  { key: 'tasks', label: '任务', symbol: $r('sys.symbol.checkmark_square') },
  { key: 'settings', label: '设置', symbol: $r('sys.symbol.gearshape') }
];

@Component
export struct BottomNav {
  @Prop current: string = 'workspaces';
  onSelect: (key: string) => void = (_key: string): void => {};

  build() {
    Row() {
      ForEach(NAV_ITEMS, (item: NavItem) => {
        Column() {
          SymbolGlyph(item.symbol)
            .fontSize(20)
            .fontColor([this.current === item.key ? MobileColor.brandRed : MobileColor.textMuted])
          Text(item.label)
            .fontSize(MobileType.tabLabel)
            .fontWeight(this.current === item.key ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.current === item.key ? MobileColor.brandRed : MobileColor.textMuted)
            .margin({ top: MobileSpacing.xxs })
        }
        .layoutWeight(1)
        .padding({ top: MobileSpacing.sm, bottom: MobileSpacing.md })
        .onClick((): void => {
          this.onSelect(item.key);
        })
      }, (item: NavItem) => item.key)
    }
    .width('100%')
    .padding({ left: MobileSpacing.sm, right: MobileSpacing.sm })
    .backgroundColor(MobileColor.sheetGroup)
    .border({ width: { top: 1 }, color: MobileColor.separator })
  }
}
