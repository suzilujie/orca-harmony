import { describe, it, expect } from '@ohos/hypium';
import { SessionController } from '../../../main/ets/common/session/session-controller';
import { PairedHost } from '../../../main/ets/common/store/pairing-store';
import { ReconnectPolicy } from '../../../main/ets/common/network/reconnect-policy';
import {
  SupervisedConnection,
  SupervisedConnectionEvents
} from '../../../main/ets/common/transport/direct-connection-supervisor';
import { DirectConnectionState } from '../../../main/ets/common/transport/direct-connection-supervisor';
import { TerminalSubscriptionCallbacks } from '../../../main/ets/common/terminal/terminal-subscription-manager';

class RecordingTerminalCallbacks implements TerminalSubscriptionCallbacks {
  events: Object[] = [];

  onEvent(event: Object): void {
    this.events.push(event);
  }

  onError(error: Error): void {
  }

  onClosed(): void {
  }
}

class FakeConnection implements SupervisedConnection {
  readonly events: SupervisedConnectionEvents;
  readonly sent: string[] = [];
  closed: boolean = false;

  constructor(events: SupervisedConnectionEvents) {
    this.events = events;
  }

  connect(): Promise<void> {
    return Promise.resolve();
  }

  isAuthenticated(): boolean {
    return true;
  }

  sendText(plaintext: string): boolean {
    this.sent.push(plaintext);
    return true;
  }

  close(): void {
    this.closed = true;
  }
}

interface ScheduledRetry {
  callback: () => void;
  delayMs: number;
}

function sampleHost(): PairedHost {
  return {
    endpoint: 'ws://127.0.0.1:6769',
    deviceToken: 'token-1',
    hostPublicKeyB64: 'D6poTtKIZ7l/Smot7l34zpdOdrcBjj8iocTPJnhXDyA=',
    pairedDeviceId: 'dev-1',
    savedAt: 1
  };
}

function delay(ms: number): Promise<void> {
  return new Promise<void>((resolve: () => void): void => {
    setTimeout((): void => {
      resolve();
    }, ms);
  });
}

export default function sessionControllerTest() {
  describe('SessionController', () => {
    it('connects_routes_rpc_and_resubscribes_after_drop', 0, async () => {
      const created: FakeConnection[] = [];
      const scheduled: ScheduledRetry[] = [];
      const states: DirectConnectionState[] = [];
      let connects = 0;
      let disconnects = 0;
      const controller = new SessionController({
        host: sampleHost(),
        clientId: 'cli-1',
        createConnection: (events: SupervisedConnectionEvents): SupervisedConnection => {
          const conn = new FakeConnection(events);
          created.push(conn);
          return conn;
        },
        policy: new ReconnectPolicy({ random: () => 0.5 }),
        schedule: (callback: () => void, delayMs: number): number => {
          scheduled.push({ callback: callback, delayMs: delayMs });
          return scheduled.length;
        },
        cancelSchedule: (): void => {},
        onStateChange: (state: DirectConnectionState): void => {
          states.push(state);
        },
        onConnected: (): void => {
          connects += 1;
        },
        onDisconnected: (): void => {
          disconnects += 1;
        }
      });
      controller.start();
      await delay(0);
      expect(controller.state()).assertEqual('connected');
      expect(created.length).assertEqual(1);
      expect(connects).assertEqual(1);

      // 在线登记终端订阅会立即发出 terminal.subscribe，且带 outputAck 能力。
      controller.terms.subscribe('term-1', new RecordingTerminalCallbacks());
      expect(created[0].sent.length).assertEqual(1);
      expect(created[0].sent[0].indexOf('"method":"terminal.subscribe"') > 0).assertTrue();
      expect(created[0].sent[0].indexOf('"outputAck":1') > 0).assertTrue();

      // 请求文本经监督器送到当前连接，回包经 onText 回到 RPC。
      const pending = controller.rpc.request('repo.list');
      expect(created[0].sent.length).assertEqual(2);
      expect(created[0].sent[1].indexOf('"method":"repo.list"') > 0).assertTrue();
      created[0].events.onText('{"id":"harmony-2","ok":true,"result":{"repos":[]}}');
      const result = await pending;
      expect(result !== null).assertTrue();

      // 掉线：在途请求被拒绝，订阅静默挂起，按策略安排一次重试。
      const inFlight = controller.rpc.request('worktree.ps');
      created[0].events.onClosed(4001, 'dropped');
      let rejected = false;
      try {
        await inFlight;
      } catch (error) {
        rejected = true;
      }
      expect(rejected).assertTrue();
      expect(disconnects).assertEqual(1);
      expect(controller.state()).assertEqual('waiting');
      expect(scheduled.length).assertEqual(1);
      expect(controller.terms.isAttached()).assertFalse();

      // 重试：新连接上线后自动重开终端订阅。
      scheduled[0].callback();
      await delay(0);
      expect(controller.state()).assertEqual('connected');
      expect(created.length).assertEqual(2);
      expect(connects).assertEqual(2);
      expect(controller.terms.isAttached()).assertTrue();
      expect(created[1].sent.length).assertEqual(1);
      expect(created[1].sent[0].indexOf('"method":"terminal.subscribe"') > 0).assertTrue();
      expect(states.indexOf('connected') >= 0).assertTrue();
      expect(states.indexOf('waiting') >= 0).assertTrue();

      controller.dispose();
      expect(created[1].closed).assertTrue();
      expect(controller.state()).assertEqual('stopped');
    });

    it('stop_closes_active_connection', 0, async () => {
      const created: FakeConnection[] = [];
      const controller = new SessionController({
        host: sampleHost(),
        createConnection: (events: SupervisedConnectionEvents): SupervisedConnection => {
          const conn = new FakeConnection(events);
          created.push(conn);
          return conn;
        }
      });
      controller.start();
      await delay(0);
      expect(controller.state()).assertEqual('connected');
      controller.stop();
      expect(created[0].closed).assertTrue();
      expect(controller.state()).assertEqual('stopped');
      controller.dispose();
    });
  });
}
