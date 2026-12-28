import { describe, it, expect } from '@ohos/hypium';
import {
  DirectRpcClient,
  DirectRpcError
} from '../../../main/ets/common/rpc/direct-rpc-client';
import {
  TerminalSendClient,
  TerminalSendOutcome,
  TerminalSendRequest,
  buildTerminalSendParams,
  parseTerminalSendResult
} from '../../../main/ets/common/terminal/terminal-send-client';

class FakeTransport {
  sent: string[] = [];

  sendText(plaintext: string): boolean {
    this.sent.push(plaintext);
    return true;
  }
}

function createClient(transport: FakeTransport): DirectRpcClient {
  return new DirectRpcClient({
    sendText: (plaintext: string): boolean => transport.sendText(plaintext),
    deviceToken: 'tok',
    requestTimeoutMs: 500
  });
}

function createSendClient(transport: FakeTransport): TerminalSendClient {
  return new TerminalSendClient({
    rpc: createClient(transport),
    terminal: 'term-1',
    clientId: 'cli-1'
  });
}

function delay(ms: number): Promise<void> {
  return new Promise<void>((resolve: () => void): void => {
    setTimeout((): void => {
      resolve();
    }, ms);
  });
}

export default function terminalSendClientTest() {
  describe('TerminalSendClient', () => {
    it('sends_terminal_send_params_and_parses_accepted_result', 0, async () => {
      const transport = new FakeTransport();
      const rpc = createClient(transport);
      const client = new TerminalSendClient({ rpc: rpc, terminal: 'term-1', clientId: 'cli-1' });
      const promise = client.sendText('ls\r');
      expect(transport.sent.length).assertEqual(1);
      expect(transport.sent[0]).assertEqual(
        '{"id":"harmony-1","deviceToken":"tok","method":"terminal.send",' +
        '"params":{"terminal":"term-1","text":"ls\\r","client":{"id":"cli-1","type":"mobile"}}}'
      );
      rpc.handleText(
        '{"id":"harmony-1","ok":true,"result":{"send":{"handle":"term-1","accepted":true,"bytesWritten":3}}}'
      );
      const outcome: TerminalSendOutcome = await promise;
      expect(outcome.accepted).assertTrue();
      expect(outcome.bytesWritten).assertEqual(3);
      expect(outcome.refusedReason === null).assertTrue();
    });

    it('builds_optional_flags_and_maps_refused_or_malformed_result', 0, async () => {
      const request: TerminalSendRequest = { text: 'x', enter: true, interrupt: false };
      const params = buildTerminalSendParams('term-1', 'cli-1', request);
      expect(JSON.stringify(params)).assertEqual(
        '{"terminal":"term-1","text":"x","client":{"id":"cli-1","type":"mobile"},"enter":true,"interrupt":false}'
      );

      const transport = new FakeTransport();
      const rpc = createClient(transport);
      const client = new TerminalSendClient({ rpc: rpc, terminal: 'term-1', clientId: 'cli-1' });
      const refusedPromise = client.sendText('x');
      rpc.handleText(
        '{"id":"harmony-1","ok":true,"result":{"send":{"handle":"term-1","accepted":false,' +
        '"bytesWritten":0,"refusedReason":"no-agent"}}}'
      );
      const refused: TerminalSendOutcome = await refusedPromise;
      expect(refused.accepted).assertFalse();
      expect(refused.bytesWritten).assertEqual(0);
      expect(refused.refusedReason).assertEqual('no-agent');

      let message = '';
      const badPromise = client.sendText('y');
      rpc.handleText('{"id":"harmony-2","ok":true,"result":{}}');
      try {
        await badPromise;
      } catch (error) {
        message = (error as Error).message;
      }
      expect(message).assertEqual('Invalid terminal.send result');

      let parseMessage = '';
      try {
        parseTerminalSendResult(null);
      } catch (error) {
        parseMessage = (error as Error).message;
      }
      expect(parseMessage).assertEqual('Invalid terminal.send result');
    });

    it('serializes_requests_in_fifo_order', 0, async () => {
      const transport = new FakeTransport();
      const rpc = createClient(transport);
      const client = new TerminalSendClient({ rpc: rpc, terminal: 'term-1', clientId: 'cli-1' });
      const first = client.sendText('a');
      const second = client.sendText('b');
      expect(transport.sent.length).assertEqual(1);
      expect(transport.sent[0].indexOf('"text":"a"') > 0).assertTrue();
      rpc.handleText(
        '{"id":"harmony-1","ok":true,"result":{"send":{"handle":"term-1","accepted":true,"bytesWritten":1}}}'
      );
      await first;
      await delay(10);
      expect(transport.sent.length).assertEqual(2);
      expect(transport.sent[1].indexOf('"text":"b"') > 0).assertTrue();
      rpc.handleText(
        '{"id":"harmony-2","ok":true,"result":{"send":{"handle":"term-1","accepted":true,"bytesWritten":1}}}'
      );
      const secondOutcome: TerminalSendOutcome = await second;
      expect(secondOutcome.accepted).assertTrue();
    });

    it('surfaces_rpc_error_and_continues_queue', 0, async () => {
      const transport = new FakeTransport();
      const rpc = createClient(transport);
      const client = new TerminalSendClient({ rpc: rpc, terminal: 'term-1', clientId: 'cli-1' });
      const first = client.sendText('a');
      const second = client.sendText('b');
      rpc.handleText(
        '{"id":"harmony-1","ok":false,"error":{"code":"unauthorized","message":"bad token"}}'
      );
      let caught: DirectRpcError | null = null;
      try {
        await first;
      } catch (error) {
        caught = error as DirectRpcError;
      }
      expect(caught !== null).assertTrue();
      if (caught !== null) {
        expect(caught.code).assertEqual('unauthorized');
        expect(caught.method).assertEqual('terminal.send');
      }
      await delay(10);
      expect(transport.sent.length).assertEqual(2);
      rpc.handleText(
        '{"id":"harmony-2","ok":true,"result":{"send":{"handle":"term-1","accepted":true,"bytesWritten":1}}}'
      );
      const secondOutcome: TerminalSendOutcome = await second;
      expect(secondOutcome.accepted).assertTrue();
    });

    it('rejects_sends_after_dispose', 0, async () => {
      const transport = new FakeTransport();
      const client = createSendClient(transport);
      client.dispose();
      let message = '';
      try {
        await client.sendText('x');
      } catch (error) {
        message = (error as Error).message;
      }
      expect(message).assertEqual('Terminal send client disposed');
      expect(transport.sent.length).assertEqual(0);
    });
  });
}
