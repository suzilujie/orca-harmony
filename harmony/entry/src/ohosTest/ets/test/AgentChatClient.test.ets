import { describe, it, expect } from '@ohos/hypium';
import { AgentChatClient } from '../../../main/ets/common/agent/agent-chat-client';
import { ChatRow, projectItem } from '../../../main/ets/common/agent/agent-session-protocol';
import { DirectRpcClient } from '../../../main/ets/common/rpc/direct-rpc-client';

function parseMap(text: string): Record<string, Object | null> {
  return JSON.parse(text) as Record<string, Object | null>;
}

function requireRow(text: string): ChatRow {
  const row = projectItem(JSON.parse(text) as Object);
  if (row === null) {
    throw new Error('row fixture is invalid');
  }
  return row;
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

    it('sends_prompt_responses_and_continue_with_real_wire_shapes', 0, async () => {
      const sent: string[] = [];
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
        },
        onError: (message: string, refusalCode: string, refusalReason: string): void => {
        },
        onClosed: (): void => {
        }
      });
      client.open();
      rpc.handleText(
        '{"id":"harmony-1","ok":true,"streaming":true,"result":{"type":"snapshot",' +
        '"sessionId":"s1","fence":5,"page":{"items":[],"submissions":[]}}}'
      );

      const approvalRow = requireRow(
        '{"itemId":"a1","revision":3,"body":{"kind":"approval","title":"执行命令",' +
        '"toolName":"bash","options":[{"id":"allow_once","label":"允许一次"}],' +
        '"resolution":{"state":"pending","selectedOptionId":null}}}'
      );
      const approvalPromise = client.respondApproval(approvalRow, 'allow_once');
      const approvalParams = parseMap(sent[sent.length - 1])['params'] as Record<string, Object | null>;
      const approvalEnvelope = approvalParams['envelope'] as Record<string, Object | null>;
      expect(approvalParams['itemId']).assertEqual('a1');
      expect(approvalParams['expectedRevision']).assertEqual(3);
      expect(approvalParams['optionId']).assertEqual('allow_once');
      expect(approvalEnvelope['expectedRuntimeFence']).assertEqual(5);
      rpc.handleText(
        '{"id":"harmony-2","ok":true,"result":{"ok":true,"replayed":false,"fence":6,' +
        '"cursor":"c1","value":{"resolved":true}}}'
      );
      expect(await approvalPromise).assertEqual('');

      const questionRow = requireRow(
        '{"itemId":"q1","revision":2,"body":{"kind":"question","question":"选哪个？",' +
        '"options":[{"id":"main","label":"主流程"}],' +
        '"resolution":{"state":"pending","selectedOptionId":null}}}'
      );
      const questionPromise = client.respondQuestion(questionRow, 'main');
      const questionFrame = parseMap(sent[sent.length - 1]);
      expect(questionFrame['method']).assertEqual('agentSession.respondToQuestion');
      const questionParams = questionFrame['params'] as Record<string, Object | null>;
      expect(questionParams['itemId']).assertEqual('q1');
      expect(questionParams['expectedRevision']).assertEqual(2);
      expect(questionParams['optionId']).assertEqual('main');
      rpc.handleText(
        '{"id":"harmony-3","ok":true,"result":{"ok":false,' +
        '"refusal":{"code":"prompt_settled","message":"该提问已结束"}}}'
      );
      expect(await questionPromise).assertEqual('该提问已结束');

      const refusedContinue = client.continueInterrupted('turn-1');
      const continueFrame = parseMap(sent[sent.length - 1]);
      expect(continueFrame['method']).assertEqual('agentSession.continueInterrupted');
      const continueParams = continueFrame['params'] as Record<string, Object | null>;
      expect(continueParams['sessionId']).assertEqual('s1');
      expect(continueParams['turnItemId']).assertEqual('turn-1');
      expect(continueParams['envelope'] === undefined).assertTrue();
      rpc.handleText(
        '{"id":"harmony-4","ok":true,"result":{"sessionId":"s1","outcome":"refused",' +
        '"reason":"not_interrupted"}}'
      );
      expect(await refusedContinue).assertEqual('无法继续该回合：not_interrupted');

      const continued = client.continueInterrupted('turn-2');
      rpc.handleText(
        '{"id":"harmony-5","ok":true,"result":{"sessionId":"s1","outcome":"continued"}}'
      );
      expect(await continued).assertEqual('');
      expect(client.isSending()).assertFalse();
      client.close();
      rpc.dispose();
    });
  });
}
