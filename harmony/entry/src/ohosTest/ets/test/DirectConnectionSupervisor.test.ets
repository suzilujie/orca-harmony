import { describe, it, expect } from '@ohos/hypium';
import { ReconnectPolicy } from '../../../main/ets/common/network/reconnect-policy';
import {
  DirectConnectionState,
  DirectConnectionSupervisor,
  SupervisedConnection,
  SupervisedConnectionEvents,
  SupervisedConnectionFactory
} from '../../../main/ets/common/transport/direct-connection-supervisor';

class FakeConnection implements SupervisedConnection {
  readonly events: SupervisedConnectionEvents;
  authenticated: boolean = false;
  closedCount: number = 0;
  readonly sent: string[] = [];
  private resolveConnect: (() => void) | null = null;
  private rejectConnect: ((error: Error) => void) | null = null;

  constructor(events: SupervisedConnectionEvents) {
    this.events = events;
  }

  connect(): Promise<void> {
    return new Promise<void>((resolve, reject) => {
      this.resolveConnect = resolve;
      this.rejectConnect = reject;
    });
  }

  isAuthenticated(): boolean {
    return this.authenticated;
  }

  sendText(plaintext: string): boolean {
    if (!this.authenticated) {
      return false;
    }
    this.sent.push(plaintext);
    return true;
  }

  close(): void {
    this.authenticated = false;
    this.closedCount += 1;
  }

  authenticate(): void {
    this.authenticated = true;
    const resolve = this.resolveConnect;
    if (resolve !== null) {
      resolve();
    }
  }

  failConnect(error: Error): void {
    const reject = this.rejectConnect;
    if (reject !== null) {
      reject(error);
    }
  }

  emitText(text: string): void {
    this.events.onText(text);
  }

  emitClosed(code: number, reason: string): void {
    this.events.onClosed(code, reason);
  }

  emitError(error: Error): void {
    this.events.onError(error);
  }
}

class FakeTransport implements SupervisedConnectionFactory {
  readonly connections: FakeConnection[] = [];
  readonly delays: number[] = [];
  private readonly timerIds: number[] = [];
  private readonly timerCallbacks: Array<() => void> = [];
  private timerSeq: number = 0;
  readonly schedule: (callback: () => void, delayMs: number) => number;
  readonly cancelSchedule: (timerId: number) => void;

  constructor() {
    this.schedule = (callback: () => void, delayMs: number): number => {
      this.timerSeq += 1;
      this.timerIds.push(this.timerSeq);
      this.timerCallbacks.push(callback);
      this.delays.push(delayMs);
      return this.timerSeq;
    };
    this.cancelSchedule = (timerId: number): void => {
      const index = this.timerIds.indexOf(timerId);
      if (index >= 0) {
        this.timerIds.splice(index, 1);
        this.timerCallbacks.splice(index, 1);
      }
    };
  }

  create(events: SupervisedConnectionEvents): SupervisedConnection {
    const connection = new FakeConnection(events);
    this.connections.push(connection);
    return connection;
  }

  pendingTimers(): number {
    return this.timerCallbacks.length;
  }

  fireNextTimer(): void {
    const callback = this.timerCallbacks.shift();
    this.timerIds.shift();
    if (callback !== undefined) {
      callback();
    }
  }

  lastConnection(): FakeConnection {
    return this.connections[this.connections.length - 1];
  }
}

async function flushPromises(): Promise<void> {
  await Promise.resolve();
  await Promise.resolve();
}

interface Harness {
  transport: FakeTransport;
  states: DirectConnectionState[];
  disconnected: string[];
  retryPlan: number[];
  texts: string[];
  connectedEvents: number[];
  supervisor: DirectConnectionSupervisor;
  advanceClock: (ms: number) => void;
}

function createHarness(): Harness {
  const transport = new FakeTransport();
  const states: DirectConnectionState[] = [];
  const disconnected: string[] = [];
  const retryPlan: number[] = [];
  const texts: string[] = [];
  const connectedEvents: number[] = [];
  let nowMs = 0;
  const policy = new ReconnectPolicy({
    random: (): number => {
      return 0.5;
    }
  });
  const supervisor = new DirectConnectionSupervisor({
    factory: transport,
    policy: policy,
    schedule: transport.schedule,
    cancelSchedule: transport.cancelSchedule,
    now: (): number => {
      return nowMs;
    },
    onStateChange: (state: DirectConnectionState): void => {
      states.push(state);
    },
    onConnected: (): void => {
      connectedEvents.push(1);
    },
    onDisconnected: (error: Error): void => {
      disconnected.push(error.message);
    },
    onRetryScheduled: (delayMs: number, failures: number): void => {
      retryPlan.push(delayMs * 10 + failures);
    },
    onText: (text: string): void => {
      texts.push(text);
    }
  });
  const harness: Harness = {
    transport: transport,
    states: states,
    disconnected: disconnected,
    retryPlan: retryPlan,
    texts: texts,
    connectedEvents: connectedEvents,
    supervisor: supervisor,
    advanceClock: (ms: number): void => {
      nowMs += ms;
    }
  };
  return harness;
}

export default function directConnectionSupervisorTest() {
  describe('DirectConnectionSupervisor', () => {
    it('connects_forwards_text_and_sends_only_while_authenticated', 0, async () => {
      const h = createHarness();
      expect(h.supervisor.stateValue()).assertEqual('idle');
      expect(h.supervisor.sendText('early')).assertFalse();
      h.supervisor.start();
      expect(h.supervisor.stateValue()).assertEqual('connecting');
      expect(h.transport.connections.length).assertEqual(1);
      expect(h.supervisor.sendText('before-auth')).assertFalse();
      h.transport.connections[0].emitText('early-frame');
      expect(h.texts.length).assertEqual(0);
      h.transport.connections[0].authenticate();
      await flushPromises();
      expect(h.supervisor.stateValue()).assertEqual('connected');
      expect(h.connectedEvents.length).assertEqual(1);
      h.transport.connections[0].emitText('hello');
      expect(h.texts.length).assertEqual(1);
      expect(h.texts[0]).assertEqual('hello');
      expect(h.supervisor.sendText('frame-1')).assertTrue();
      expect(h.transport.connections[0].sent[0]).assertEqual('frame-1');
      h.supervisor.stop();
      expect(h.supervisor.stateValue()).assertEqual('stopped');
      expect(h.transport.connections[0].closedCount >= 1).assertTrue();
    });

    it('backs_off_with_growing_delays_after_connect_failures', 0, async () => {
      const h = createHarness();
      h.supervisor.start();
      h.transport.connections[0].failConnect(new Error('dial failed'));
      await flushPromises();
      expect(h.supervisor.stateValue()).assertEqual('waiting');
      expect(h.disconnected[0]).assertEqual('dial failed');
      expect(h.transport.delays[0]).assertEqual(250);
      expect(h.retryPlan[0]).assertEqual(2501);
      expect(h.transport.pendingTimers()).assertEqual(1);
      h.transport.fireNextTimer();
      expect(h.transport.connections.length).assertEqual(2);
      expect(h.supervisor.stateValue()).assertEqual('connecting');
      h.transport.connections[1].failConnect(new Error('refused'));
      await flushPromises();
      expect(h.transport.delays[1]).assertEqual(500);
      expect(h.retryPlan[1]).assertEqual(5002);
      h.transport.fireNextTimer();
      h.transport.connections[2].failConnect(new Error('refused again'));
      await flushPromises();
      expect(h.transport.delays[2]).assertEqual(1000);
      expect(h.supervisor.consecutiveFailures()).assertEqual(3);
      h.transport.fireNextTimer();
      h.transport.connections[3].authenticate();
      await flushPromises();
      expect(h.supervisor.stateValue()).assertEqual('connected');
      expect(h.connectedEvents.length).assertEqual(1);
    });

    it('drops_an_established_connection_and_ignores_stale_callbacks', 0, async () => {
      const h = createHarness();
      h.supervisor.start();
      const first = h.transport.connections[0];
      first.authenticate();
      await flushPromises();
      first.emitClosed(1001, 'going away');
      expect(h.supervisor.stateValue()).assertEqual('waiting');
      expect(h.disconnected[0]).assertEqual('Connection closed (1001 going away)');
      expect(first.closedCount >= 1).assertTrue();
      expect(h.supervisor.sendText('while-waiting')).assertFalse();
      h.transport.fireNextTimer();
      expect(h.transport.connections.length).assertEqual(2);
      const second = h.transport.connections[1];
      first.emitText('stale-text');
      first.emitError(new Error('stale-error'));
      expect(h.texts.length).assertEqual(0);
      expect(h.transport.pendingTimers()).assertEqual(0);
      second.authenticate();
      await flushPromises();
      second.emitText('fresh');
      expect(h.texts.length).assertEqual(1);
      expect(h.texts[0]).assertEqual('fresh');
      second.emitError(new Error('socket error'));
      expect(h.supervisor.stateValue()).assertEqual('waiting');
      expect(h.disconnected[1]).assertEqual('socket error');
      expect(h.transport.delays[h.transport.delays.length - 1]).assertEqual(500);
    });

    it('resets_failures_only_after_a_stable_connection', 0, async () => {
      const h = createHarness();
      h.supervisor.start();
      h.transport.connections[0].failConnect(new Error('one'));
      await flushPromises();
      h.transport.fireNextTimer();
      h.transport.connections[1].failConnect(new Error('two'));
      await flushPromises();
      expect(h.supervisor.consecutiveFailures()).assertEqual(2);

      h.transport.fireNextTimer();
      h.transport.connections[2].authenticate();
      await flushPromises();
      h.advanceClock(30000);
      h.transport.connections[2].emitClosed(1006, 'lost');
      expect(h.supervisor.consecutiveFailures()).assertEqual(1);
      expect(h.transport.delays[h.transport.delays.length - 1]).assertEqual(250);

      h.transport.fireNextTimer();
      h.transport.connections[3].authenticate();
      await flushPromises();
      h.advanceClock(5000);
      h.transport.connections[3].emitClosed(1006, 'lost again');
      expect(h.supervisor.consecutiveFailures()).assertEqual(2);
      expect(h.transport.delays[h.transport.delays.length - 1]).assertEqual(500);
    });

    it('stops_cleanly_and_can_restart', 0, async () => {
      const h = createHarness();
      h.supervisor.start();
      h.transport.connections[0].failConnect(new Error('down'));
      await flushPromises();
      expect(h.transport.pendingTimers()).assertEqual(1);
      h.supervisor.stop();
      expect(h.supervisor.stateValue()).assertEqual('stopped');
      expect(h.transport.pendingTimers()).assertEqual(0);
      h.transport.fireNextTimer();
      expect(h.transport.connections.length).assertEqual(1);

      h.supervisor.start();
      expect(h.supervisor.stateValue()).assertEqual('connecting');
      expect(h.supervisor.consecutiveFailures()).assertEqual(0);
      expect(h.transport.connections.length).assertEqual(2);
      h.transport.connections[1].authenticate();
      await flushPromises();
      const active = h.transport.connections[1];
      h.supervisor.stop();
      active.emitText('late');
      expect(h.texts.length).assertEqual(0);
      expect(h.supervisor.stateValue()).assertEqual('stopped');
      expect(h.transport.pendingTimers()).assertEqual(0);
    });
  });
}
