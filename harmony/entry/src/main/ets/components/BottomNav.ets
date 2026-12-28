/**
 * 底部标签栏（bottom tab bar）：对齐官方移动端底部 Tab 样式。
 * 平铺在页面底部的标签栏，顶部一条细分隔线，当前项用主题蓝高亮，其余为次要文字色；
 * 无渐变与悬浮胶囊。终端页与配对页不显示。
 */

import { MobileColor, MobileSpacing, MobileType } from '../common/ui/mobile-theme';

export interface NavItem {
  key: string;
  label: string;
  icon: string;
}

export const NAV_ITEMS: NavItem[] = [
  { key: 'workspaces', label: '工作区', icon: '▦' },
  { key: 'terminals', label: '终端', icon: '▸' },
  { key: 'diff', label: '改动', icon: '±' },
  { key: 'tasks', label: '任务', icon: '☑' },
  { key: 'settings', label: '设置', icon: '⋯' }
];

@Component
export struct BottomNav {
  @Prop current: string = 'workspaces';
  onSelect: (key: string) => void = (_key: string): void => {};

  build() {
    Row() {
      ForEach(NAV_ITEMS, (item: NavItem) => {
        Column() {
          Text(item.icon)
            .fontSize(17)
            .fontColor(this.current === item.key ? MobileColor.accentBlue : MobileColor.textMuted)
          Text(item.label)
            .fontSize(MobileType.tabLabel)
            .fontWeight(this.current === item.key ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.current === item.key ? MobileColor.accentBlue : MobileColor.textMuted)
            .margin({ top: MobileSpacing.xxs })
        }
        .layoutWeight(1)
        .padding({ top: MobileSpacing.sm, bottom: MobileSpacing.xsm })
        .onClick((): void => {
          this.onSelect(item.key);
        })
      }, (item: NavItem) => item.key)
    }
    .width('100%')
    .padding({ left: MobileSpacing.sm, right: MobileSpacing.sm })
    .backgroundColor(MobileColor.bgBase)
    .border({ width: { top: 1 }, color: MobileColor.separator })
  }
}
