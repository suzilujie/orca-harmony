/**
 * 结构化智能体会话的客户端能力（client capability）声明。
 * 认证时随 E2EE v2 token 凭据上报给主机；主机按能力决定是否放行 agentSession.* 请求与采用哪种事件格式。
 * 只声明本客户端确实能处理的项，取值与桌面端共享能力契约一致。
 */

/** 允许调用结构化会话的订阅、发送、审批、取消与继续方法 */
export const STRUCTURED_AGENT_SESSION_CAPABILITY: string = 'agent-session.structured.v1';

/** 订阅事件保留原生回合条目（turn item），便于识别中断回合并显示「继续」 */
export const AGENT_SESSION_TURN_ITEM_CAPABILITY: string = 'agent-session.turn-item.v1';

/** 发送结果按交接返回而不是等到整段回复结束，避免长回答触发手机端 RPC 超时 */
export const AGENT_SESSION_PENDING_SEND_RESULT_CAPABILITY: string = 'agent-session.pending-send-result.v1';

/** 手机端结构化会话的基础能力列表；压缩帧等传输能力由连接层另行追加 */
export function agentSessionClientCapabilities(): string[] {
  return [
    STRUCTURED_AGENT_SESSION_CAPABILITY,
    AGENT_SESSION_TURN_ITEM_CAPABILITY,
    AGENT_SESSION_PENDING_SEND_RESULT_CAPABILITY
  ];
}
