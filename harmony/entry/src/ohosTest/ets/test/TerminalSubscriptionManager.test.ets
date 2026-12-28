import { describe, it, expect } from '@ohos/hypium';
import { DirectRpcClient } from '../../../main/ets/common/rpc/direct-rpc-client';
import {
  TERMINAL_OPCODE_OUTPUT,
  encodeTerminalStreamFrame,
  encodeTerminalStreamText
} from '../../../main/ets/common/terminal/terminal-stream-protocol';
import { TerminalStreamEvent } from '../../../main/ets/common/terminal/terminal-stream-router';
import {
  TerminalSubscriptionCallbacks,
  TerminalSubscriptionManager
} from '../../../main/ets/common/terminal/terminal-subscription-manager';
import { TerminalViewport } from '../../../main/ets/common/terminal/terminal-subscribe-client';

function parseMap(text: string): Record<string, Object | null> {
  return JSON.parse(text) as Record<string, Object | null>;
}

function outputFrame(streamId: number, text: string): Uint8Array {
  return encodeTerminalStreamFrame({
    opcode: TERMINAL_OPCODE_OUTPUT,
    streamId: streamId,
    seq: 1,
    flags: 0,
    payload: encodeTerminalStreamText(text)
  });
}

function subscribeOpener(id: string, streamId: number): string {
  return '{"id":"' + id + '","ok":true,"streaming":true,"result":{"type":"subscribed","streamId":' + streamId + '}}';
}

interface Recorder {
  events: Object[];
  errors: Error[];
  closed: number[];
  callbacks: TerminalSubscriptionCallbacks;
}

function createRecorder(): Recorder {
  const events: Object[] = [];
  const errors: Error[] = [];
  const closed: number[] = [];
  const callbacks: TerminalSubscriptionCallbacks = {
    onEvent: (event: Object): void => {
      events.push(event);
    },
    onError: (error: Error): void => {
      errors.push(error);
    },
    onClosed: (): void => {
      closed.push(1);
    }
  };
  const recorder: Recorder = { events: events, errors: errors, closed: closed, callbacks: callbacks };
  return recorder;
}

export default function terminalSubscriptionManagerTest() {
  describe('TerminalSubscriptionManager', () => {
    it('opens_only_when_attached_and_reattaches_after_suspend', 0, () => {
      const sent: string[] = [];
      const rpc = new DirectRpcClient({
        sendText: (plaintext: string): boolean => {
          sent.push(plaintext);
          return true;
        },
        deviceToken: 'tok',
        requestTimeoutMs: 5000
      });
      const manager = new TerminalSubscriptionManager({ rpc: rpc, clientId: 'cli-9' });
      const recorder = createRecorder();
      const viewport: TerminalViewport = { cols: 80, rows: 24 };
      manager.subscribe('term-1', recorder.callbacks, viewport);
      expect(manager.has('term-1')).assertTrue();
      expect(manager.isAttached()).assertFalse();
      expect(manager.activeCount()).assertEqual(0);
      expect(sent.length).assertEqual(0);

      manager.attach();
      expect(manager.isAttached()).assertTrue();
      expect(manager.activeCount()).assertEqual(1);
      expect(sent.length).assertEqual(1);
      const first = parseMap(sent[0]);
      expect(first['id']).assertEqual('harmony-1');
      expect(first['method']).assertEqual('terminal.subscribe');
      const firstParams = first['params'] as Record<string, Object | null>;
      expect(firstParams['terminal']).assertEqual('term-1');

      rpc.handleText(subscribeOpener('harmony-1', 5));
      rpc.handleBinary(outputFrame(5, 'one'));
      expect(recorder.events.length).assertEqual(2);
      expect((recorder.events[1] as TerminalStreamEvent).chunk).assertEqual('one');

      manager.suspend();
      expect(manager.isAttached()).assertFalse();
      expect(manager.activeCount()).assertEqual(0);
      expect(sent.length).assertEqual(1);
      rpc.handleDisconnected(new Error('drop'));
      rpc.handleBinary(outputFrame(5, 'ignored'));
      expect(recorder.errors.length).assertEqual(0);
      expect(recorder.events.length).assertEqual(2);

      manager.attach();
      expect(manager.activeCount()).assertEqual(1);
      expect(sent.length).assertEqual(2);
      expect(parseMap(sent[1])['id']).assertEqual('harmony-2');
      rpc.handleText(subscribeOpener('harmony-2', 9));
      rpc.handleBinary(outputFrame(9, 'two'));
      expect(recorder.events.length).assertEqual(4);
      expect((recorder.events[3] as TerminalStreamEvent).chunk).assertEqual('two');

      manager.unsubscribe('term-1');
      expect(manager.has('term-1')).assertFalse();
      expect(manager.activeCount()).assertEqual(0);
      expect(sent.length).assertEqual(3);
      const unsubscribeFrame = parseMap(sent[2]);
      expect(unsubscribeFrame['id']).assertEqual('harmony-3');
      expect(unsubscribeFrame['method']).assertEqual('terminal.unsubscribe');
      const unsubscribeParams = unsubscribeFrame['params'] as Record<string, Object | null>;
      expect(unsubscribeParams['subscriptionId']).assertEqual('term-1:cli-9');
      expect(unsubscribeParams['requestId']).assertEqual('harmony-2');
      rpc.handleBinary(outputFrame(9, 'late'));
      expect(recorder.events.length).assertEqual(4);
      rpc.dispose();
    });

    it('replaces_existing_subscriptions_and_forgets_finished_streams', 0, () => {
      const sent: string[] = [];
      const rpc = new DirectRpcClient({
        sendText: (plaintext: string): boolean => {
          sent.push(plaintext);
          return true;
        },
        deviceToken: 'tok',
        requestTimeoutMs: 5000
      });
      const manager = new TerminalSubscriptionManager({ rpc: rpc, clientId: 'cli-9' });
      manager.attach();
      const firstRecorder = createRecorder();
      const secondRecorder = createRecorder();
      manager.subscribe('term-2', firstRecorder.callbacks);
      expect(sent.length).assertEqual(1);

      const viewport: TerminalViewport = { cols: 100, rows: 30 };
      manager.subscribe('term-2', secondRecorder.callbacks, viewport);
      expect(sent.length).assertEqual(3);
      const replaceUnsubscribe = parseMap(sent[1]);
      expect(replaceUnsubscribe['method']).assertEqual('terminal.unsubscribe');
      const replaceParams = replaceUnsubscribe['params'] as Record<string, Object | null>;
      expect(replaceParams['requestId']).assertEqual('harmony-1');
      expect(parseMap(sent[2])['id']).assertEqual('harmony-3');
      expect(manager.activeCount()).assertEqual(1);

      rpc.handleText(subscribeOpener('harmony-3', 3));
      rpc.handleText('{"id":"harmony-3","ok":true,"streaming":true,"result":{"type":"end"}}');
      expect(secondRecorder.closed.length).assertEqual(1);
      expect(firstRecorder.closed.length).assertEqual(0);
      expect(manager.activeCount()).assertEqual(0);
      rpc.handleBinary(outputFrame(3, 'after-end'));
      expect(secondRecorder.events.length).assertEqual(1);

      manager.attach();
      expect(sent.length).assertEqual(4);
      expect(parseMap(sent[3])['id']).assertEqual('harmony-4');
      expect(manager.activeCount()).assertEqual(1);
      rpc.handleText('{"id":"harmony-4","ok":false,"error":{"code":"method_not_found","message":"unknown"}}');
      expect(secondRecorder.errors.length).assertEqual(1);
      expect(secondRecorder.errors[0].message).assertEqual('method_not_found: unknown');
      expect(manager.activeCount()).assertEqual(0);

      manager.unsubscribe('term-2');
      expect(manager.has('term-2')).assertFalse();
      expect(sent.length).assertEqual(4);
      rpc.dispose();
    });
  });
}
