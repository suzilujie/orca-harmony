/**
 * 移动端主题令牌：与官方移动端 mobile/src/theme/mobile-theme.ts 对齐。
 * 颜色走资源（resources/base 浅色、resources/dark 深色）跟随系统深浅色；
 * 间距 spacing、圆角 radii、字号 type 采用官方同一刻度。
 */
export class MobileColor {
  static readonly bgBase: Resource = $r('app.color.m_bg_base');
  static readonly bgPanel: Resource = $r('app.color.m_bg_panel');
  static readonly bgRaised: Resource = $r('app.color.m_bg_raised');
  static readonly borderSubtle: Resource = $r('app.color.m_border_subtle');
  static readonly separator: Resource = $r('app.color.m_separator');
  static readonly editorSurface: Resource = $r('app.color.m_editor_surface');
  static readonly sheetSurface: Resource = $r('app.color.m_sheet_surface');
  static readonly sheetGroup: Resource = $r('app.color.m_sheet_group');
  static readonly groupedPage: Resource = $r('app.color.m_grouped_page');
  static readonly composerSurface: Resource = $r('app.color.m_composer_surface');
  static readonly composerBorder: Resource = $r('app.color.m_composer_border');
  static readonly composerControl: Resource = $r('app.color.m_composer_control');
  static readonly answerCardSurface: Resource = $r('app.color.m_answer_card_surface');
  static readonly answerCardBorder: Resource = $r('app.color.m_answer_card_border');
  static readonly answerCardRow: Resource = $r('app.color.m_answer_card_row');
  static readonly answerCardTextSecondary: Resource = $r('app.color.m_answer_card_text_secondary');
  static readonly answerCardDestructiveText: Resource = $r('app.color.m_answer_card_destructive_text');
  static readonly inputBorder: Resource = $r('app.color.m_input_border');
  static readonly chatCanvas: Resource = $r('app.color.m_chat_canvas');
  static readonly chatPanel: Resource = $r('app.color.m_chat_panel');
  static readonly chatUserSurface: Resource = $r('app.color.m_chat_user_surface');
  static readonly markdownCodeBlock: Resource = $r('app.color.m_markdown_code_block');
  static readonly textPrimary: Resource = $r('app.color.m_text_primary');
  static readonly textSecondary: Resource = $r('app.color.m_text_secondary');
  static readonly textMuted: Resource = $r('app.color.m_text_muted');
  static readonly surfaceBright: Resource = $r('app.color.m_surface_bright');
  static readonly createActionFill: Resource = $r('app.color.m_create_action_fill');
  static readonly onCreateActionFill: Resource = $r('app.color.m_on_create_action_fill');
  static readonly accentBlue: Resource = $r('app.color.m_accent_blue');
  static readonly onAccent: Resource = $r('app.color.m_on_accent');
  static readonly statusGreen: Resource = $r('app.color.m_status_green');
  static readonly statusAmber: Resource = $r('app.color.m_status_amber');
  static readonly statusAmberText: Resource = $r('app.color.m_status_amber_text');
  static readonly statusRed: Resource = $r('app.color.m_status_red');
  static readonly statusRedTint: Resource = $r('app.color.m_status_red_tint');
  static readonly statusAmberTint: Resource = $r('app.color.m_status_amber_tint');
  static readonly failedLabelFill: Resource = $r('app.color.m_failed_label_fill');
  static readonly failedLabelText: Resource = $r('app.color.m_failed_label_text');
  static readonly agentQuestionText: Resource = $r('app.color.m_agent_question_text');
  static readonly agentQuestionTint: Resource = $r('app.color.m_agent_question_tint');
  static readonly countBadge: Resource = $r('app.color.m_count_badge');
  static readonly onCountBadge: Resource = $r('app.color.m_on_count_badge');
  static readonly diffAddedBg: Resource = $r('app.color.m_diff_added_bg');
  static readonly diffDeletedBg: Resource = $r('app.color.m_diff_deleted_bg');
  static readonly diffAddedSign: Resource = $r('app.color.m_diff_added_sign');
  static readonly diffDeletedSign: Resource = $r('app.color.m_diff_deleted_sign');
  static readonly diffLineNumber: Resource = $r('app.color.m_diff_line_number');
  static readonly terminalBg: Resource = $r('app.color.m_terminal_bg');
}

/** 官方 spacing：xxs 2, xs 4, xsm 6, sm 8, md 12, lg 16, lgx 20, xl 24, xxl 32 */
export class MobileSpacing {
  static readonly xxs: number = 2;
  static readonly xs: number = 4;
  static readonly xsm: number = 6;
  static readonly sm: number = 8;
  static readonly md: number = 12;
  static readonly lg: number = 16;
  static readonly lgx: number = 20;
  static readonly xl: number = 24;
  static readonly xxl: number = 32;
  static readonly screenInset: number = 16;
}

/** 官方 radii：可点控件 12、标签胶囊 999、内容面 16、浮层 24、图标块 10、小标记 4 */
export class MobileRadii {
  static readonly control: number = 12;
  static readonly pill: number = 999;
  static readonly surface: number = 16;
  static readonly floating: number = 24;
  static readonly tile: number = 10;
  static readonly mark: number = 4;
}

/** 官方 type 刻度的字号（lineHeight 约为字号的 1.2~1.4 倍，页面按需取整） */
export class MobileType {
  static readonly pageTitle: number = 25;
  static readonly homeTabTitle: number = 23;
  static readonly detailTitle: number = 19;
  static readonly navTitle: number = 17;
  static readonly sectionHeader: number = 14;
  static readonly sectionHeaderProminent: number = 17;
  static readonly rowTitle: number = 16;
  static readonly rowSubtitle: number = 14;
  static readonly body: number = 16;
  static readonly footnote: number = 14;
  static readonly meta: number = 13;
  static readonly badge: number = 11;
  static readonly countBadge: number = 12;
  static readonly tabLabel: number = 11;
  static readonly button: number = 16;
  static readonly buttonCompact: number = 14;
  static readonly code: number = 15;
}
