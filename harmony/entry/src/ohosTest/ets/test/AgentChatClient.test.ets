import { describe, it, expect } from '@ohos/hypium';
import { AgentChatClient } from '../../../main/ets/common/agent/agent-chat-client';
import { DirectRpcClient } from '../../../main/ets/common/rpc/direct-rpc-client';

function parseMap(text: string): Record<string, Object | null> {
  return JSON.parse(text) as Record<string, Object | null>;
}

export default function agentChatClientTest() {
  describe('AgentChatClient', () => {
    it('clears_send_pending_on_accepted_result_and_tracks_running_turn', 0, async () => {
      const sent: string[] = [];
      const errors: string[] = [];
      let updates = 0;
      const rpc = new DirectRpcClient({
        sendText: (plaintext: string): boolean => {
          sent.push(plaintext);
          return true;
        },
        deviceToken: 'tok',
        requestTimeoutMs: 5000
      });
      const client = new AgentChatClient(rpc, 's1', {
        onUpdate: (): void => {
          updates += 1;
        },
        onError: (message: string, refusalCode: string, refusalReason: string): void => {
          errors.push(message + '|' + refusalCode + '|' + refusalReason);
        },
        onClosed: (): void => {
        }
      });
      client.open();
      expect(sent.length).assertEqual(1);
      expect(parseMap(sent[0])['method']).assertEqual('agentSession.subscribe');
      rpc.handleText(
        '{"id":"harmony-1","ok":true,"streaming":true,"result":{"type":"snapshot",' +
        '"sessionId":"s1","fence":5,"page":{"items":[],"submissions":[]}}}'
      );
      expect(updates).assertEqual(1);
      expect(client.isWorking()).assertFalse();

      const sendPromise = client.send('hi');
      expect(client.isSending()).assertTrue();
      expect(sent.length).assertEqual(2);
      const sendFrame = parseMap(sent[1]);
      expect(sendFrame['method']).assertEqual('agentSession.send');
      const sendParams = sendFrame['params'] as Record<string, Object | null>;
      const envelope = sendParams['envelope'] as Record<string, Object | null>;
      expect(envelope['expectedRuntimeFence']).assertEqual(5);
      rpc.handleText(
        '{"id":"harmony-2","ok":true,"result":{"ok":true,"replayed":false,"fence":6,' +
        '"cursor":"c1","value":{"clientMessageId":"m1",' +
        '"submission":{"clientMessageId":"m1","dispatchState":"pending"}}}}'
      );
      const sentResult = await sendPromise;
      expect(sentResult).assertEqual('');
      expect(client.isSending()).assertFalse();

      rpc.handleText(
        '{"id":"harmony-1","ok":true,"streaming":true,"result":{"type":"batch",' +
        '"sessionId":"s1","fence":7,"batch":{"cursor":"c2","items":[' +
        '{"itemId":"u1","revision":1,"body":{"kind":"turn","state":"running"}}],' +
        '"removedItemIds":[]}}}'
      );
      expect(client.isWorking()).assertTrue();
      rpc.handleText(
        '{"id":"harmony-1","ok":true,"streaming":true,"result":{"type":"batch",' +
        '"sessionId":"s1","fence":8,"batch":{"cursor":"c3","items":[' +
        '{"itemId":"u1","revision":2,"body":{"kind":"turn","state":"completed"}}],' +
        '"removedItemIds":[]}}}'
      );
      expect(client.isWorking()).assertFalse();

      const refusedPromise = client.send('again');
      rpc.handleText(
        '{"id":"harmony-3","ok":true,"result":{"ok":false,' +
        '"refusal":{"code":"stale_fence","message":"栅栏过期"}}}'
      );
      expect(await refusedPromise).assertEqual('栅栏过期');
      expect(client.isSending()).assertFalse();
      expect(errors.length).assertEqual(0);
      client.close();
      rpc.dispose();
    });
  });
}
