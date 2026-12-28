import { describe, it, expect } from '@ohos/hypium';
import {
  RECONNECT_BACKOFF_BASE_MS,
  RECONNECT_BACKOFF_CEILING_MS,
  RECONNECT_BACKOFF_MIN_MS,
  ReconnectPolicy,
  STABLE_CONNECTION_MS
} from '../../../main/ets/common/network/reconnect-policy';

function policyWithRandom(fraction: number): ReconnectPolicy {
  return new ReconnectPolicy({
    random: (): number => {
      return fraction;
    }
  });
}

export default function reconnectPolicyTest() {
  describe('ReconnectPolicy', () => {
    it('follows_the_mobile_backoff_curve_with_full_jitter', 0, () => {
      expect(RECONNECT_BACKOFF_MIN_MS).assertEqual(250);
      expect(RECONNECT_BACKOFF_BASE_MS).assertEqual(500);
      expect(RECONNECT_BACKOFF_CEILING_MS).assertEqual(30000);
      expect(STABLE_CONNECTION_MS).assertEqual(30000);
      const half = policyWithRandom(0.5);
      expect(half.delayMs(1)).assertEqual(250);
      expect(half.delayMs(2)).assertEqual(500);
      expect(half.delayMs(3)).assertEqual(1000);
      expect(half.delayMs(6)).assertEqual(8000);
      expect(half.delayMs(7)).assertEqual(15000);
      expect(half.delayMs(8)).assertEqual(15000);
      const high = policyWithRandom(0.99);
      expect(high.delayMs(1)).assertEqual(495);
      expect(high.delayMs(7)).assertEqual(29700);
      expect(high.delayMs(40)).assertEqual(29700);
      const capped = policyWithRandom(1);
      expect(capped.delayMs(1)).assertEqual(499);
      expect(capped.delayMs(30)).assertEqual(29999);
    });

    it('floors_jitter_below_the_minimum_and_clamps_bad_fractions', 0, () => {
      const zero = policyWithRandom(0);
      expect(zero.delayMs(1)).assertEqual(250);
      expect(zero.delayMs(8)).assertEqual(250);
      const negative = policyWithRandom(-0.4);
      expect(negative.delayMs(3)).assertEqual(250);
      const notANumber = policyWithRandom(Number.NaN);
      expect(notANumber.delayMs(3)).assertEqual(250);
      const overOne = policyWithRandom(1.5);
      expect(overOne.delayMs(2)).assertEqual(999);
    });

    it('counts_consecutive_failures_and_returns_the_next_delay', 0, () => {
      const policy = policyWithRandom(0.5);
      expect(policy.consecutiveFailures()).assertEqual(0);
      expect(policy.recordFailure()).assertEqual(250);
      expect(policy.consecutiveFailures()).assertEqual(1);
      expect(policy.recordFailure()).assertEqual(500);
      expect(policy.consecutiveFailures()).assertEqual(2);
      expect(policy.recordFailure()).assertEqual(1000);
      expect(policy.consecutiveFailures()).assertEqual(3);
      policy.reset();
      expect(policy.consecutiveFailures()).assertEqual(0);
      expect(policy.recordFailure()).assertEqual(250);
    });

    it('resets_only_after_a_stable_connection_and_ignores_short_lived_ones', 0, () => {
      const policy = policyWithRandom(0.5);
      policy.recordFailure();
      policy.recordFailure();
      expect(policy.consecutiveFailures()).assertEqual(2);
      expect(policy.noteConnectionDuration(STABLE_CONNECTION_MS - 1)).assertFalse();
      expect(policy.consecutiveFailures()).assertEqual(2);
      expect(policy.noteConnectionDuration(STABLE_CONNECTION_MS)).assertTrue();
      expect(policy.consecutiveFailures()).assertEqual(0);
      expect(policy.noteConnectionDuration(STABLE_CONNECTION_MS)).assertFalse();
    });

    it('defaults_to_the_platform_random_generator_within_bounds', 0, () => {
      const policy = new ReconnectPolicy();
      for (let i = 0; i < 5; i++) {
        const delay = policy.recordFailure();
        expect(delay >= RECONNECT_BACKOFF_MIN_MS && delay < RECONNECT_BACKOFF_CEILING_MS).assertTrue();
      }
      expect(policy.consecutiveFailures()).assertEqual(5);
    });
  });
}
