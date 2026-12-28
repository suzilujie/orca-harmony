import { describe, it, expect } from '@ohos/hypium';
import { TerminalOutputAck } from '../../../main/ets/common/terminal/terminal-output-ack';

interface AckCall {
  token: string;
  units: number;
}

class AckRecorder {
  calls: AckCall[] = [];
  failNext: boolean = false;

  send(token: string, units: number): Promise<void> {
    this.calls.push({ token: token, units: units });
    if (this.failNext) {
      this.failNext = false;
      return Promise.reject(new Error('ack failed'));
    }
    return Promise.resolve();
  }
}

function event(json: string): Object {
  return JSON.parse(json) as Object;
}

function delay(ms: number): Promise<void> {
  return new Promise<void>((resolve: () => void): void => {
    setTimeout((): void => {
      resolve();
    }, ms);
  });
}

export default function terminalOutputAckTest() {
  describe('TerminalOutputAck', () => {
    it('flushes_on_delay_and_on_batch_threshold', 0, async () => {
      const recorder = new AckRecorder();
      const ack = new TerminalOutputAck({
        send: (token: string, units: number): Promise<void> => recorder.send(token, units),
        batchUnits: 10,
        delayMs: 15
      });
      ack.handleEvent(event('{"type":"subscribed","streamToken":"tok-1","outputAck":true}'));
      expect(ack.hasToken()).assertTrue();
      ack.handleEvent(event('{"type":"data","chunk":"abcd"}'));
      expect(recorder.calls.length).assertEqual(0);
      expect(ack.getPendingUnits()).assertEqual(4);
      await delay(40);
      expect(recorder.calls.length).assertEqual(1);
      expect(recorder.calls[0].token).assertEqual('tok-1');
      expect(recorder.calls[0].units).assertEqual(4);
      ack.handleEvent(event('{"type":"data","chunk":"0123456789"}'));
      expect(recorder.calls.length).assertEqual(2);
      expect(recorder.calls[1].units).assertEqual(10);
      expect(ack.getPendingUnits()).assertEqual(0);
      ack.dispose();
    });

    it('ignores_output_without_echoed_output_ack_and_token', 0, async () => {
      const recorder = new AckRecorder();
      const ack = new TerminalOutputAck({
        send: (token: string, units: number): Promise<void> => recorder.send(token, units),
        batchUnits: 2,
        delayMs: 15
      });
      ack.handleEvent(event('{"type":"subscribed","streamToken":"tok-1"}'));
      expect(ack.hasToken()).assertFalse();
      ack.handleEvent(event('{"type":"data","chunk":"abcd"}'));
      expect(ack.getPendingUnits()).assertEqual(0);
      await delay(30);
      expect(recorder.calls.length).assertEqual(0);
      ack.handleEvent(event('{"type":"subscribed","outputAck":true,"streamToken":7}'));
      expect(ack.hasToken()).assertFalse();
      ack.handleEvent(event('{"type":"scrollback","chunk":"abc"}'));
      ack.handleEvent(event('{"type":"resized","cols":100,"rows":30}'));
      expect(ack.getPendingUnits()).assertEqual(0);
      expect(ack.getFlushCount()).assertEqual(0);
      ack.dispose();
    });

    it('new_subscription_token_drops_pending_units_and_timer', 0, async () => {
      const recorder = new AckRecorder();
      const ack = new TerminalOutputAck({
        send: (token: string, units: number): Promise<void> => recorder.send(token, units),
        batchUnits: 100,
        delayMs: 20
      });
      ack.handleEvent(event('{"type":"subscribed","streamToken":"tok-1","outputAck":true}'));
      ack.handleEvent(event('{"type":"data","chunk":"abc"}'));
      ack.handleEvent(event('{"type":"subscribed","streamToken":"tok-2","outputAck":true}'));
      expect(ack.getPendingUnits()).assertEqual(0);
      await delay(40);
      expect(recorder.calls.length).assertEqual(0);
      ack.handleEvent(event('{"type":"data","chunk":"de"}'));
      ack.flush();
      expect(recorder.calls.length).assertEqual(1);
      expect(recorder.calls[0].token).assertEqual('tok-2');
      expect(recorder.calls[0].units).assertEqual(2);
      ack.dispose();
    });

    it('restores_units_after_failed_ack_and_retries', 0, async () => {
      const recorder = new AckRecorder();
      recorder.failNext = true;
      const ack = new TerminalOutputAck({
        send: (token: string, units: number): Promise<void> => recorder.send(token, units),
        batchUnits: 100,
        delayMs: 15
      });
      ack.handleEvent(event('{"type":"subscribed","streamToken":"tok-1","outputAck":true}'));
      ack.handleEvent(event('{"type":"data","chunk":"abcde"}'));
      ack.flush();
      expect(recorder.calls.length).assertEqual(1);
      await delay(10);
      expect(ack.getPendingUnits()).assertEqual(5);
      await delay(30);
      expect(recorder.calls.length).assertEqual(2);
      expect(recorder.calls[1].token).assertEqual('tok-1');
      expect(recorder.calls[1].units).assertEqual(5);
      expect(ack.getPendingUnits()).assertEqual(0);
      ack.dispose();
    });

    it('drops_units_when_not_current_and_stops_after_dispose', 0, async () => {
      const recorder = new AckRecorder();
      let current = true;
      const ack = new TerminalOutputAck({
        send: (token: string, units: number): Promise<void> => recorder.send(token, units),
        batchUnits: 100,
        delayMs: 10,
        isCurrent: (): boolean => current
      });
      ack.handleEvent(event('{"type":"subscribed","streamToken":"tok-1","outputAck":true}'));
      current = false;
      ack.handleEvent(event('{"type":"data","chunk":"abcd"}'));
      await delay(30);
      expect(recorder.calls.length).assertEqual(0);
      expect(ack.getPendingUnits()).assertEqual(0);

      current = true;
      ack.handleEvent(event('{"type":"data","chunk":"xy"}'));
      ack.flush();
      expect(recorder.calls.length).assertEqual(1);
      expect(recorder.calls[0].units).assertEqual(2);

      ack.dispose();
      ack.handleEvent(event('{"type":"data","chunk":"zzz"}'));
      await delay(30);
      expect(recorder.calls.length).assertEqual(1);
      expect(ack.getPendingUnits()).assertEqual(0);
    });
  });
}
