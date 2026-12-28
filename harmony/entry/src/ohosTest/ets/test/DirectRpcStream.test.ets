import { describe, it, expect } from '@ohos/hypium';
import { DirectRpcClient, DirectRpcSubscription } from '../../../main/ets/common/rpc/direct-rpc-client';
import { DirectRpcStreamCallbacks, DirectRpcStreamError } from '../../../main/ets/common/rpc/direct-rpc-streams';
import {
  TERMINAL_OPCODE_OUTPUT,
  encodeTerminalStreamFrame,
  encodeTerminalStreamText
} from '../../../main/ets/common/terminal/terminal-stream-protocol';
import { TerminalStreamEvent } from '../../../main/ets/common/terminal/terminal-stream-router';
import {
  HarmonyTerminalSubscription,
  TerminalSubscribeArgs,
  TerminalViewport,
  buildTerminalSubscribeParams,
  buildTerminalUnsubscribeParams
} from '../../../main/ets/common/terminal/terminal-subscribe-client';

interface SubscribeParams {
  terminal: string;
}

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

function errorMessageOf(action: () => void): string {
  try {
    action();
  } catch (error) {
    return (error as Error).message;
  }
  return '';
}

export default function directRpcStreamTest() {
  describe('DirectRpcStream', () => {
    it('routes_streaming_frames_and_terminal_binary_frames', 0, () => {
      const sent: string[] = [];
      const events: Object[] = [];
      const errors: Error[] = [];
      let closedCount = 0;
      const rpc = new DirectRpcClient({
        sendText: (plaintext: string): boolean => {
          sent.push(plaintext);
          return true;
        },
        deviceToken: 'tok',
        requestTimeoutMs: 5000
      });
      const callbacks: DirectRpcStreamCallbacks = {
        onEvent: (event: Object): void => {
          events.push(event);
        },
        onError: (error: Error): void => {
          errors.push(error);
        },
        onClosed: (): void => {
          closedCount += 1;
        }
      };
      const subscribeParams: SubscribeParams = { terminal: 'term-1' };
      const subscription = rpc.subscribe('terminal.subscribe', subscribeParams, callbacks);
      expect(subscription.requestId).assertEqual('harmony-1');
      const request = parseMap(sent[0]);
      expect(request['id']).assertEqual('harmony-1');
      expect(request['deviceToken']).assertEqual('tok');
      expect(request['method']).assertEqual('terminal.subscribe');

      rpc.handleText(
        '{"id":"harmony-1","ok":true,"streaming":true,"result":{"type":"subscribed","streamId":7,"lines":["boot"],"truncated":false}}'
      );
      expect(events.length).assertEqual(1);
      const opener = events[0] as Record<string, Object | null>;
      expect(opener['type']).assertEqual('subscribed');
      expect(opener['streamId']).assertEqual(7);

      rpc.handleBinary(outputFrame(7, 'hi'));
      expect(events.length).assertEqual(2);
      const data = events[1] as TerminalStreamEvent;
      expect(data.type).assertEqual('data');
      expect(data.streamId).assertEqual(7);
      expect(data.chunk).assertEqual('hi');

      rpc.handleText('{"id":"harmony-1","ok":true,"streaming":true,"result":{"type":"end"}}');
      expect(closedCount).assertEqual(1);
      expect(errors.length).assertEqual(0);
      rpc.handleBinary(outputFrame(7, 'late'));
      expect(events.length).assertEqual(2);
      rpc.dispose();
    });

    it('ends_streams_on_error_frame_disconnect_or_dispose', 0, () => {
      const sent: string[] = [];
      let available = true;
      const errors: Error[] = [];
      const events: Object[] = [];
      const rpc = new DirectRpcClient({
        sendText: (plaintext: string): boolean => {
          if (!available) {
            return false;
          }
          sent.push(plaintext);
          return true;
        },
        deviceToken: 'tok',
        requestTimeoutMs: 5000
      });
      const callbacks: DirectRpcStreamCallbacks = {
        onEvent: (event: Object): void => {
          events.push(event);
        },
        onError: (error: Error): void => {
          errors.push(error);
        },
        onClosed: (): void => {}
      };
      const subscribeParams: SubscribeParams = { terminal: 'term-1' };
      const otherParams: SubscribeParams = { terminal: 'term-2' };
      rpc.subscribe('terminal.subscribe', subscribeParams, callbacks);
      rpc.handleText('{"id":"harmony-1","ok":false,"error":{"code":"method_not_found","message":"unknown"}}');
      expect(errors.length).assertEqual(1);
      expect(errors[0].message).assertEqual('method_not_found: unknown');

      available = false;
      rpc.subscribe('terminal.subscribe', subscribeParams, callbacks);
      expect(errors.length).assertEqual(2);
      expect(errors[1].message).assertEqual('RPC transport is not ready');

      available = true;
      rpc.subscribe('terminal.subscribe', subscribeParams, callbacks);
      rpc.subscribe('terminal.subscribe', otherParams, callbacks);
      rpc.handleDisconnected(new Error('socket closed'));
      expect(errors.length).assertEqual(4);
      expect(errors[2].message).assertEqual('socket closed');
      expect(errors[3].message).assertEqual('socket closed');

      const sentBeforeDispose = sent.length;
      rpc.subscribe('terminal.subscribe', subscribeParams, callbacks);
      rpc.dispose();
      expect(errors.length).assertEqual(5);
      expect(errors[4].message).assertEqual('RPC client disposed');
      rpc.subscribe('terminal.subscribe', subscribeParams, callbacks);
      expect(errors.length).assertEqual(6);
      expect(errors[5].message).assertEqual('RPC client disposed');
      expect(sent.length).assertEqual(sentBeforeDispose + 1);
      expect(events.length).assertEqual(0);
    });

    it('exposes_refusal_details_from_error_frames', 0, () => {
      const sent: string[] = [];
      const errors: Error[] = [];
      const rpc = new DirectRpcClient({
        sendText: (plaintext: string): boolean => {
          sent.push(plaintext);
          return true;
        },
        deviceToken: 'tok',
        requestTimeoutMs: 5000
      });
      const callbacks: DirectRpcStreamCallbacks = {
        onEvent: (event: Object): void => {},
        onError: (error: Error): void => {
          errors.push(error);
        },
        onClosed: (): void => {}
      };
      const subscribeParams: SubscribeParams = { terminal: 'agent-1' };
      rpc.subscribe('agentSession.subscribe', subscribeParams, callbacks);
      rpc.handleText(
        '{"id":"harmony-1","ok":false,"error":{"code":"runtime_error",' +
        '"message":"structured_agent_session_unsupported",' +
        '"data":{"refusal":{"code":"structured_agent_session_unsupported",' +
        '"details":{"reason":"clientCapabilityMissing"}}}}}'
      );
      expect(errors.length).assertEqual(1);
      const refusal = errors[0] as DirectRpcStreamError;
      expect(refusal instanceof DirectRpcStreamError).assertTrue();
      expect(refusal.message).assertEqual('runtime_error: structured_agent_session_unsupported');
      expect(refusal.code).assertEqual('runtime_error');
      expect(refusal.refusalCode).assertEqual('structured_agent_session_unsupported');
      expect(refusal.refusalReason).assertEqual('clientCapabilityMissing');

      rpc.subscribe('agentSession.subscribe', subscribeParams, callbacks);
      rpc.handleText('{"id":"harmony-2","ok":false,"error":{"code":"forbidden","message":"no"}}');
      expect(errors.length).assertEqual(2);
      const plain = errors[1] as DirectRpcStreamError;
      expect(plain.message).assertEqual('forbidden: no');
      expect(plain.refusalCode).assertEqual('');
      expect(plain.refusalReason).assertEqual('');
      rpc.dispose();
    });

    it('keeps_streams_and_unary_requests_on_separate_ids', 0, async () => {
      const sent: string[] = [];
      const events: Object[] = [];
      const rpc = new DirectRpcClient({
        sendText: (plaintext: string): boolean => {
          sent.push(plaintext);
          return true;
        },
        deviceToken: 'tok',
        requestTimeoutMs: 5000
      });
      const callbacks: DirectRpcStreamCallbacks = {
        onEvent: (event: Object): void => {
          events.push(event);
        },
        onError: (error: Error): void => {
          if (error.message.length === 0) {
            events.push(error);
          }
        },
        onClosed: (): void => {}
      };
      const subscribeParams: SubscribeParams = { terminal: 'term-1' };
      const subscription = rpc.subscribe('terminal.subscribe', subscribeParams, callbacks);
      const pending = rpc.request('worktree.ps');
      expect(subscription.requestId).assertEqual('harmony-1');
      expect(parseMap(sent[1])['id']).assertEqual('harmony-2');
      rpc.handleText('{"id":"harmony-2","ok":true,"result":{"worktrees":[]}}');
      const result = await pending;
      expect(result !== null && !Array.isArray(result)).assertTrue();
      expect(events.length).assertEqual(0);
      rpc.handleText('{"id":"harmony-1","ok":true,"streaming":true,"result":{"type":"subscribed","streamId":7}}');
      expect(events.length).assertEqual(1);
      rpc.dispose();
    });

    it('builds_terminal_subscribe_and_unsubscribe_params', 0, () => {
      const viewport: TerminalViewport = { cols: 80, rows: 24 };
      const args: TerminalSubscribeArgs = {
        terminal: 'term-1',
        clientId: 'cli-9',
        viewport: viewport,
        intent: 'user'
      };
      const withViewport = buildTerminalSubscribeParams(args);
      expect(withViewport.terminal).assertEqual('term-1');
      expect(withViewport.client.id).assertEqual('cli-9');
      expect(withViewport.client.type).assertEqual('mobile');
      expect(withViewport.capabilities.terminalBinaryStream).assertEqual(1);
      expect(withViewport.viewport !== undefined && withViewport.viewport.cols === 80).assertTrue();
      expect(withViewport.viewport !== undefined && withViewport.viewport.rows === 24).assertTrue();
      expect(withViewport.intent).assertEqual('user');

      const minimalArgs: TerminalSubscribeArgs = { terminal: 'term-2', clientId: 'cli-9' };
      const minimal = buildTerminalSubscribeParams(minimalArgs);
      expect(minimal.viewport === undefined).assertTrue();
      expect(minimal.intent === undefined).assertTrue();

      const unsubscribe = buildTerminalUnsubscribeParams('term-1', 'cli-9', 'harmony-1');
      expect(unsubscribe.subscriptionId).assertEqual('term-1:cli-9');
      expect(unsubscribe.client.id).assertEqual('cli-9');
      expect(unsubscribe.requestId).assertEqual('harmony-1');
    });

    it('opens_and_closes_a_harmony_terminal_subscription', 0, () => {
      const sent: string[] = [];
      const events: Object[] = [];
      const errors: Error[] = [];
      let closedCount = 0;
      const rpc = new DirectRpcClient({
        sendText: (plaintext: string): boolean => {
          sent.push(plaintext);
          return true;
        },
        deviceToken: 'tok',
        requestTimeoutMs: 5000
      });
      const viewport: TerminalViewport = { cols: 90, rows: 30 };
      const subscription = new HarmonyTerminalSubscription({
        rpc: rpc,
        terminal: 'term-1',
        clientId: 'cli-9',
        viewport: viewport,
        onEvent: (event: Object): void => {
          events.push(event);
        },
        onError: (error: Error): void => {
          errors.push(error);
        },
        onClosed: (): void => {
          closedCount += 1;
        }
      });
      const handle: DirectRpcSubscription = subscription.open();
      expect(handle.requestId).assertEqual('harmony-1');
      expect(subscription.activeRequestId()).assertEqual('harmony-1');
      const subscribeFrame = parseMap(sent[0]);
      expect(subscribeFrame['method']).assertEqual('terminal.subscribe');
      const params = subscribeFrame['params'] as Record<string, Object | null>;
      expect(params['terminal']).assertEqual('term-1');

      rpc.handleText('{"id":"harmony-1","ok":true,"streaming":true,"result":{"type":"subscribed","streamId":11}}');
      rpc.handleBinary(outputFrame(11, 'from-sim'));
      expect(events.length).assertEqual(2);
      const data = events[1] as TerminalStreamEvent;
      expect(data.chunk).assertEqual('from-sim');

      subscription.close();
      expect(subscription.activeRequestId() === null).assertTrue();
      expect(sent.length).assertEqual(2);
      const unsubscribeFrame = parseMap(sent[1]);
      expect(unsubscribeFrame['method']).assertEqual('terminal.unsubscribe');
      const unsubscribeParams = unsubscribeFrame['params'] as Record<string, Object | null>;
      expect(unsubscribeParams['subscriptionId']).assertEqual('term-1:cli-9');
      expect(unsubscribeParams['requestId']).assertEqual('harmony-1');
      rpc.handleText('{"id":"harmony-2","ok":true,"result":null}');
      rpc.handleBinary(outputFrame(11, 'after-close'));
      expect(events.length).assertEqual(2);
      subscription.close();
      expect(sent.length).assertEqual(2);
      expect(errorMessageOf(() => {
        subscription.open();
      })).assertEqual('Terminal subscription is closed');
      expect(errors.length).assertEqual(0);
      expect(closedCount).assertEqual(0);
      rpc.dispose();
    });
  });
}
