/**
 * 直连重连退避（direct reconnect backoff）。常数与移动端 mobile-relay-retry-delays.ts 一致：
 * 第 n 次连续失败的上限为 min(30s, 500ms × 2^(n-1))，在 [0, cap) 内取完整抖动并保底 250ms，避免同时重连与忙等；
 * 连接稳定满 30s 后失败计数归零。随机源可注入，便于测试确定值。
 */

export const RECONNECT_BACKOFF_MIN_MS: number = 250;
export const RECONNECT_BACKOFF_BASE_MS: number = 500;
export const RECONNECT_BACKOFF_CEILING_MS: number = 30000;
export const STABLE_CONNECTION_MS: number = 30000;
const MAX_BACKOFF_EXPONENT: number = 20;

export interface ReconnectPolicyOptions {
  random?: () => number;
}

export class ReconnectPolicy {
  private readonly random: () => number;
  private failures: number = 0;

  constructor(options?: ReconnectPolicyOptions) {
    this.random = options !== undefined && options.random !== undefined ? options.random : Math.random;
  }

  /** 当前连续失败次数。 */
  consecutiveFailures(): number {
    return this.failures;
  }

  /** 第 failures 次连续失败（从 1 起）的等待毫秒数。 */
  delayMs(failures: number): number {
    const exponent = Math.min(Math.max(0, failures - 1), MAX_BACKOFF_EXPONENT);
    const cap = Math.min(RECONNECT_BACKOFF_CEILING_MS, RECONNECT_BACKOFF_BASE_MS * Math.pow(2, exponent));
    return Math.max(RECONNECT_BACKOFF_MIN_MS, Math.floor(cap * clampFraction(this.random())));
  }

  /** 记录一次失败并返回下一次重连等待毫秒数。 */
  recordFailure(): number {
    this.failures += 1;
    return this.delayMs(this.failures);
  }

  /** 连接持续了多少毫秒后判定稳定；达标且此前有失败时归零并返回 true。 */
  noteConnectionDuration(elapsedMs: number): boolean {
    if (elapsedMs >= STABLE_CONNECTION_MS && this.failures > 0) {
      this.failures = 0;
      return true;
    }
    return false;
  }

  reset(): void {
    this.failures = 0;
  }
}

function clampFraction(value: number): number {
  if (!Number.isFinite(value) || value <= 0) {
    return 0;
  }
  if (value >= 1) {
    return 0.999999999;
  }
  return value;
}
