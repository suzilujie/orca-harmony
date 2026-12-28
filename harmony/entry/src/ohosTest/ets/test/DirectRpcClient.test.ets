import { describe, it, expect } from '@ohos/hypium';
import {
  DirectRpcClient,
  DirectRpcError
} from '../../../main/ets/common/rpc/direct-rpc-client';

interface WorktreeParams {
  limit: number;
}

class FakeTransport {
  sent: string[] = [];
  sendResult: boolean = true;

  sendText(plaintext: string): boolean {
    if (!this.sendResult) {
      return false;
    }
    this.sent.push(plaintext);
    return true;
  }
}

function createClient(transport: FakeTransport, timeoutMs: number = 500): DirectRpcClient {
  return new DirectRpcClient({
    sendText: (plaintext: string): boolean => transport.sendText(plaintext),
    deviceToken: 'tok',
    requestTimeoutMs: timeoutMs
  });
}

async function expectRejectMessage(promise: Promise<Object | null>, message: string): Promise<void> {
  let actual = '';
  try {
    await promise;
  } catch (error) {
    const asError = error as Error;
    actual = asError.message;
  }
  expect(actual).assertEqual(message);
}

export default function directRpcClientTest() {
  describe('DirectRpcClient', () => {
    it('sends_request_envelope_and_resolves_matching_result', 0, async () => {
      const transport = new FakeTransport();
      const client = createClient(transport);
      const params: WorktreeParams = { limit: 2 };
      const promise = client.request('worktree.ps', params);
      expect(transport.sent.length).assertEqual(1);
      expect(transport.sent[0]).assertEqual(
        '{"id":"harmony-1","deviceToken":"tok","method":"worktree.ps","params":{"limit":2}}'
      );

      client.handleText('not-json');
      client.handleText('{"id":"other","ok":true,"result":{}}');
      client.handleText('{"id":"harmony-1","ok":true,"result":{"worktrees":[]}}');
      const result: Object | null = await promise;
      expect(result !== null).assertTrue();
      expect(JSON.stringify(result)).assertEqual('{"worktrees":[]}');
    });

    it('omits_params_when_not_provided_and_maps_error_reply', 0, async () => {
      const transport = new FakeTransport();
      const client = createClient(transport);
      const promise = client.request('repo.list');
      expect(transport.sent[0]).assertEqual(
        '{"id":"harmony-1","deviceToken":"tok","method":"repo.list"}'
      );
      client.handleText(
        '{"id":"harmony-1","ok":false,"error":{"code":"unauthorized","message":"bad token"}}'
      );

      let caught: DirectRpcError | null = null;
      try {
        await promise;
      } catch (error) {
        caught = error as DirectRpcError;
      }
      expect(caught !== null).assertTrue();
      if (caught !== null) {
        expect(caught.code).assertEqual('unauthorized');
        expect(caught.message).assertEqual('bad token');
        expect(caught.method).assertEqual('repo.list');
      }
    });

    it('rejects_when_transport_is_not_ready_or_times_out', 0, async () => {
      const transport = new FakeTransport();
      const client = createClient(transport, 30);
      transport.sendResult = false;
      await expectRejectMessage(client.request('worktree.ps'), 'RPC transport is not ready');

      transport.sendResult = true;
      await expectRejectMessage(client.request('slow.method'), 'RPC request timeout: slow.method');
    });

    it('rejects_pending_requests_on_disconnect_and_dispose', 0, async () => {
      const transport = new FakeTransport();
      const client = createClient(transport);
      const first = client.request('one');
      const second = client.request('two');
      client.handleDisconnected(new Error('closed'));
      await expectRejectMessage(first, 'closed');
      await expectRejectMessage(second, 'closed');

      const third = client.request('three');
      client.dispose();
      await expectRejectMessage(third, 'RPC client disposed');
      await expectRejectMessage(client.request('four'), 'RPC client disposed');
    });
  });
}
