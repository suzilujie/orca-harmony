/**
 * 结构化会话错误的用户文案：按主机拒绝（refusal）里的原因（reason）区分能力缺失、电脑端未启用等，
 * 不再把所有 structured_agent_session_unsupported 都说成智能体不支持。
 */

export const STRUCTURED_AGENT_SESSION_UNSUPPORTED_CODE: string = 'structured_agent_session_unsupported';

function isStructuredUnsupported(refusalCode: string, message: string): boolean {
  return refusalCode === STRUCTURED_AGENT_SESSION_UNSUPPORTED_CODE ||
    message.indexOf(STRUCTURED_AGENT_SESSION_UNSUPPORTED_CODE) >= 0;
}

/**
 * message 为流层拼出的错误文本；refusalCode 与 refusalReason 来自主机 error.data.refusal，
 * 旧主机或非结构化错误传入空串即可。
 */
export function describeAgentSessionError(message: string, refusalCode: string, refusalReason: string): string {
  if (!isStructuredUnsupported(refusalCode, message)) {
    return message;
  }
  if (refusalReason === 'clientCapabilityMissing') {
    return '手机端缺少主机要求的结构化会话能力，请更新应用后重试';
  }
  if (refusalReason === 'hostDisabled') {
    return '电脑端未启用结构化会话，无法打开这个会话';
  }
  if (refusalReason === 'hostUnsupported') {
    return '电脑端不支持这个智能体的结构化会话，请更新桌面端';
  }
  return '这个会话暂时无法在手机端打开结构化对话，请到电脑上查看';
}
