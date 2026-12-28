import { describe, it, expect } from '@ohos/hypium';
import { PairingRelayOffer } from '../../../main/ets/common/pairing/pairing-code';
import {
  RelayDirectorMoveNotNewerError,
  resolvePairingInviteThroughDirector
} from '../../../main/ets/common/relay/relay-director';
import {
  RelayLinkSocket,
  RelayLinkSocketFactory,
  RelaySocketEvents
} from '../../../main/ets/common/relay/relay-socket';

class FakeDirectorSocket implements RelayLinkSocket {
  readonly OPEN: number = 1;
  readyState: number = 0;
  bufferedAmount: number = 0;
  sent: (string | Uint8Array)[] = [];
  connectCalls: number = 0;
  closedCount: number = 0;
  private readonly events: RelaySocketEvents;

  constructor(events: RelaySocketEvents) {
    this.events = events;
  }

  connect(): Promise<void> {
    this.connectCalls += 1;
    return Promise.resolve();
  }

  send(frame: string | Uint8Array): void {
    this.sent.push(frame);
  }

  close(): void {
    this.closedCount += 1;
    this.readyState = 3;
  }

  emitOpen(): void {
    this.readyState = 1;
    this.events.onOpen();
  }

  emitMessage(data: string | ArrayBuffer): void {
    this.events.onMessage(data);
  }

  emitClose(code: number, reason: string): void {
    this.events.onClose(code, reason);
  }
}

class DirectorCapture {
  socket: FakeDirectorSocket | null = null;
  url: string = '';
  headers: Record<string, string> = {};
}

function makeOffer(): PairingRelayOffer {
  return {
    v: 1,
    directorUrl: 'https://director.relay.onorca.dev',
    cellUrl: 'https://relay-c1.onorca.dev',
    assignmentEpoch: 3,
    relayHostId: 'AbCdEfGhIjKlMnOp',
    inviteToken: 'invite-tok',
    e2eeFraming: 2,
    inviteExpiresAt: 1700000000000
  };
}

function makeFactory(capture: DirectorCapture): RelayLinkSocketFactory {
  return (url: string, headers: Record<string, string>, events: RelaySocketEvents): RelayLinkSocket => {
    capture.url = url;
    capture.headers = headers;
    const socket = new FakeDirectorSocket(events);
    capture.socket = socket;
    return socket;
  };
}

function requireSocket(capture: DirectorCapture): FakeDirectorSocket {
  if (capture.socket === null) {
    throw new Error('socket was not created');
  }
  return capture.socket;
}

function errorMessage(error: Object): string {
  return (error as Error).message;
}

export default function relayDirectorTest() {
  describe('RelayDirector', () => {
    it('resolves_newer_cell_move_and_updates_offer', 0, async () => {
      const capture = new DirectorCapture();
      const promise = resolvePairingInviteThroughDirector({
        relay: makeOffer(),
        createSocket: makeFactory(capture)
      });
      const socket = requireSocket(capture);
      expect(capture.url).assertEqual('wss://director.relay.onorca.dev/v1/connect/AbCdEfGhIjKlMnOp');
      expect(Object.keys(capture.headers).length).assertEqual(0);
      expect(socket.connectCalls).assertEqual(1);
      socket.emitOpen();
      expect(socket.sent.length).assertEqual(1);
      const auth = JSON.parse(socket.sent[0] as string) as Record<string, Object | null>;
      expect(auth['type']).assertEqual('relay-auth');
      expect(auth['v']).assertEqual(1);
      expect(auth['mode']).assertEqual('connect');
      expect(auth['credential']).assertEqual('invite-tok');
      socket.emitMessage('{"type":"relay-moved","v":1,"cellUrl":"https://relay-c2.onorca.dev","assignmentEpoch":4}');
      const updated = await promise;
      expect(updated.cellUrl).assertEqual('https://relay-c2.onorca.dev');
      expect(updated.assignmentEpoch).assertEqual(4);
      expect(updated.relayHostId).assertEqual('AbCdEfGhIjKlMnOp');
      expect(updated.directorUrl).assertEqual('https://director.relay.onorca.dev');
      expect(updated.inviteToken).assertEqual('invite-tok');
      expect(updated.e2eeFraming).assertEqual(2);
      expect(updated.inviteExpiresAt).assertEqual(1700000000000);
      expect(socket.closedCount).assertEqual(1);
    });

    it('rejects_stale_or_equal_assignment_epoch', 0, async () => {
      const capture = new DirectorCapture();
      const promise = resolvePairingInviteThroughDirector({
        relay: makeOffer(),
        createSocket: makeFactory(capture)
      });
      const socket = requireSocket(capture);
      socket.emitOpen();
      socket.emitMessage('{"type":"relay-moved","v":1,"cellUrl":"https://relay-c9.onorca.dev","assignmentEpoch":3}');
      let caught: RelayDirectorMoveNotNewerError | null = null;
      try {
        await promise;
      } catch (error) {
        if (error instanceof RelayDirectorMoveNotNewerError) {
          caught = error as RelayDirectorMoveNotNewerError;
        }
      }
      expect(caught !== null).assertTrue();
      const error = caught as RelayDirectorMoveNotNewerError;
      expect(error.cellUrl).assertEqual('https://relay-c9.onorca.dev');
      expect(error.assignmentEpoch).assertEqual(3);
      expect(error.currentCellUrl).assertEqual('https://relay-c1.onorca.dev');
      expect(error.currentAssignmentEpoch).assertEqual(3);
      expect(socket.closedCount).assertEqual(1);
    });

    it('rejects_malformed_or_extra_field_move', 0, async () => {
      const capture = new DirectorCapture();
      const promise = resolvePairingInviteThroughDirector({
        relay: makeOffer(),
        createSocket: makeFactory(capture)
      });
      const socket = requireSocket(capture);
      socket.emitOpen();
      socket.emitMessage('{"type":"relay-moved","v":1,"cellUrl":"https://relay-c2.onorca.dev",' +
        '"assignmentEpoch":9,"extra":true}');
      let message = '';
      try {
        await promise;
      } catch (error) {
        message = errorMessage(error);
      }
      expect(message).assertEqual('invalid relay director move');
      expect(socket.closedCount).assertEqual(1);
    });

    it('rejects_binary_move_and_close_before_move', 0, async () => {
      const capture = new DirectorCapture();
      const promise = resolvePairingInviteThroughDirector({
        relay: makeOffer(),
        createSocket: makeFactory(capture)
      });
      const socket = requireSocket(capture);
      socket.emitOpen();
      socket.emitClose(4401, 'invalid invite');
      let message = '';
      try {
        await promise;
      } catch (error) {
        message = errorMessage(error);
      }
      expect(message).assertEqual('relay director closed before move: 4401');

      const captureBinary = new DirectorCapture();
      const binaryPromise = resolvePairingInviteThroughDirector({
        relay: makeOffer(),
        createSocket: makeFactory(captureBinary)
      });
      requireSocket(captureBinary).emitMessage(new ArrayBuffer(4));
      let binaryMessage = '';
      try {
        await binaryPromise;
      } catch (error) {
        binaryMessage = errorMessage(error);
      }
      expect(binaryMessage).assertEqual('invalid relay director move');
    });

    it('rejects_on_timeout', 0, async () => {
      const capture = new DirectorCapture();
      const promise = resolvePairingInviteThroughDirector({
        relay: makeOffer(),
        timeoutMs: 25,
        createSocket: makeFactory(capture)
      });
      const socket = requireSocket(capture);
      socket.emitOpen();
      let message = '';
      try {
        await promise;
      } catch (error) {
        message = errorMessage(error);
      }
      expect(message).assertEqual('relay director resolution timed out');
      expect(socket.closedCount).assertEqual(1);
    });
  });
}
