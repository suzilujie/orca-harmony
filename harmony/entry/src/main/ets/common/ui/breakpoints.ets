/**
 * 断点与多端布局（breakpoints & multi-device layout）：
 * 窗口宽度 ≥ 600vp 视为宽屏（wide breakpoint），在宽屏下改动页与文件页切换成左右双列；
 * 窗口宽度由媒体查询（media query）监听并同步到 AppStorage，页面用 @StorageProp 读取。
 */

import { mediaquery, UIContext } from '@kit.ArkUI';

/** 宽屏断点阈值（wide breakpoint），单位 vp。 */
export const WIDE_BREAKPOINT_VP: number = 600;

/** 媒体查询条件（media query condition），与 WIDE_BREAKPOINT_VP 保持一致。 */
export const WIDE_MEDIA_QUERY: string = '(min-width: 600vp)';

/** AppStorage 键：当前是否为宽屏双列布局（isWideLayout）。 */
export const WIDE_LAYOUT_KEY: string = 'isWideLayout';

/** 单列页面内容最大宽度（vp）：平板与 2in1 上避免列表行被横向拉得过宽。 */
export const CONTENT_MAX_WIDTH: number = 720;

/** 宽屏双列布局里左列（列表列）固定宽度（vp）。 */
export const MASTER_COLUMN_WIDTH: number = 320;

/** 宽屏监听器（wide layout watcher）：跟随组件生命周期启停，异常时退回窄屏单列。 */
export class WideLayoutWatcher {
  private listener: mediaquery.MediaQueryListener | null = null;

  private readonly onResult: (result: mediaquery.MediaQueryResult) => void =
    (result: mediaquery.MediaQueryResult): void => {
      AppStorage.setOrCreate<boolean>(WIDE_LAYOUT_KEY, result.matches === true);
    };

  /** 开始监听窗口宽度；立即同步一次当前匹配结果。 */
  start(uiContext: UIContext): void {
    this.stop();
    try {
      const listener = uiContext.getMediaQuery().matchMediaSync(WIDE_MEDIA_QUERY);
      AppStorage.setOrCreate<boolean>(WIDE_LAYOUT_KEY, listener.matches === true);
      listener.on('change', this.onResult);
      this.listener = listener;
    } catch (error) {
      AppStorage.setOrCreate<boolean>(WIDE_LAYOUT_KEY, false);
      this.listener = null;
    }
  }

  /** 停止监听并注销回调。 */
  stop(): void {
    const listener = this.listener;
    this.listener = null;
    if (listener !== null) {
      listener.off('change', this.onResult);
    }
  }
}
