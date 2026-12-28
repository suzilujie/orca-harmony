import { describe, it, expect } from '@ohos/hypium';
import { decodeBase64 } from '../../../main/ets/common/e2ee/e2ee-codec';
import { PairedE2EEKeyPair } from '../../../main/ets/common/e2ee/e2ee-x25519';
import {
  RelayE2eeLink,
  RelayE2eeLinkOptions
} from '../../../main/ets/common/relay/relay-e2ee-link';
import {
  RelayOuterError,
  RelayPhoneHello,
  isRelayExplicitCredentialRejection,
  isRelayHostOffline
} from '../../../main/ets/common/relay/relay-protocol';
import {
  RelayLinkSocket,
  RelayLinkSocketFactory,
  RelaySocketEvents
} from '../../../main/ets/common/relay/relay-socket';

const VECTOR_RELAY_HOST_ID = 'AbCdEfGhIjKlMnOp';
const VECTOR_DEVICE_TOKEN = 'device-token-123';
const VECTOR_DESKTOP_PUBLIC_KEY_B64 = 'D6poTtKIZ7l/Smot7l34zpdOdrcBjj8iocTPJnhXDyA=';
const VECTOR_CLIENT_PUBLIC_KEY_B64 = 'e06Qm75//kTEZaIgA31gjuNYl9Me+XLwf3SJLLD3PxM=';
const VECTOR_HELLO_TEXT = '{"type":"e2ee_hello","v":2,"clientPublicKeyB64":' +
  '"e06Qm75//kTEZaIgA31gjuNYl9Me+XLwf3SJLLD3PxM=","clientNonceB64":' +
  '"AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8=","capabilities":{"framing":[2],' +
  '"payloadKinds":["text","binary"],"ciphers":["aes-256-gcm"]},"context":{"protocol":' +
  '"orca-mobile-e2ee","initiator":"mobile","responder":"desktop","transport":"relay",' +
  '"relayHostId":"AbCdEfGhIjKlMnOp"}}';
const VECTOR_HELLO_HEADER_B64URL = 'eyJ0eXBlIjoiZTJlZV9oZWxsbyIsInYiOjIsImNsaWVudFB1YmxpY0tleUI2' +
  'NCI6ImUwNlFtNzUvL2tURVphSWdBMzFnanVOWWw5TWUrWEx3ZjNTSkxMRDNQ' +
  'eE09IiwiY2xpZW50Tm9uY2VCNjQiOiJBQUVDQXdRRkJnY0lDUW9MREEwT0R4' +
  'QVJFaE1VRlJZWEdCa2FHeHdkSGg4PSIsImNhcGFiaWxpdGllcyI6eyJmcmFt' +
  'aW5nIjpbMl0sInBheWxvYWRLaW5kcyI6WyJ0ZXh0IiwiYmluYXJ5Il0sImNp' +
  'cGhlcnMiOlsiYWVzLTI1Ni1nY20iXX0sImNvbnRleHQiOnsicHJvdG9jb2wi' +
  'OiJvcmNhLW1vYmlsZS1lMmVlIiwiaW5pdGlhdG9yIjoibW9iaWxlIiwicmVz' +
  'cG9uZGVyIjoiZGVza3RvcCIsInRyYW5zcG9ydCI6InJlbGF5IiwicmVsYXlI' +
  'b3N0SWQiOiJBYkNkRWZHaElqS2xNbk9wIn19';
const VECTOR_READY_TEXT = '{"type":"e2ee_ready","v":2,"desktopPublicKeyB64":' +
  '"D6poTtKIZ7l/Smot7l34zpdOdrcBjj8iocTPJnhXDyA=","clientNonceB64":' +
  '"AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8=","desktopNonceB64":' +
  '"ICEiIyQlJicoKSorLC0uLzAxMjM0NTY3ODk6Ozw9Pj8=","selection":{"framing":2,' +
  '"payloadKinds":["text","binary"],"cipher":"aes-256-gcm"},"context":{"protocol":' +
  '"orca-mobile-e2ee","initiator":"mobile","responder":"desktop","transport":"relay",' +
  '"relayHostId":"AbCdEfGhIjKlMnOp"}}';
const VECTOR_AUTH_FRAME = 'tI4CAAAAAAAAAAAAZOcYn09APkBmyY3FJwWC4f+vgrcwhH5Ew0KuVm+RG2zo2uiE8qs' +
  'prHLPzbkCk2/BwmYu045XWquTBDgZF4Sz7EqBcBXpsZgKmqux8GGawS+GK7clX8sfxsUOoLwtzEsqKwAXvEafU4++NDSWRCjRtTViTzT/zl7' +
  'I+ZO2NjemawmRLIo9erYv5chkXEVV4A==';
const VECTOR_AUTHENTICATED_FRAME = 'tI4CAgAAAAAAAAAAubtEVnclncu2LXaknDPTdEaG6tOP1BE+SGPoiIL08Lfi' +
  'NrS3CEFRVEVHao8rbMa3XuGbfBqxWk8rqAnfNfxUHniy8PduXTsnA4a3EUeZgb0ztqXO2mXdW19gAHxDR4cRh7HzBDpCRn1nj2Ui9w3Twai2d' +
  'iTFlg==';
const VECTOR_REQUEST_TEXT = '{"jsonrpc":"2.0","id":1,"method":"ping"}';
const VECTOR_CLIENT_REQUEST_FRAME = 'tI4CAAAAAAAAAAABfPPIaXklS+wWNZO+oUnUToYKHalZt4tyV5A9z5NlpJO+a' +
  'Exlwn9+RFARAYN0f4micq2rvUNrl+k=';
const VECTOR_REPLY_TEXT = '{"jsonrpc":"2.0","id":1,"result":"pong"}';
const VECTOR_SERVER_REPLY_FRAME = 'tI4CAgAAAAAAAAABNGFKpZE8gfmpB2DLQDZQLWQMbvN7LMd5dWYW2YKgi2Wv3Dk' +
  'Cwr1k62N06AA4tdq7ASNL9pziLxM=';
const VECTOR_TRANSCRIPT_HASH_B64 = 'dY3W0MZTmdlJpweb/H3dU6Nyb0Qr+2DIJX/wGC15azg=';

const INVITE_HELLO = '{"type":"relay-hello","ok":true,"credentialKind":"invite","leaseExpiresAt":1700000000000}';
const INVITE_FORWARDED_HELLO = '{"type":"relay-hello","ok":true,"credentialKind":"invite",' +
  '"leaseExpiresAt":1700000000000,"e2eeHelloForwarded":true}';

class FakeLinkSocket implements RelayLinkSocket {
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

  emitError(error: Error): void {
    this.events.onError(error);
  }
}

class LinkRecorder {
  socket: FakeLinkSocket | null = null;
  url: string = '';
  headers: Record<string, string> = {};
  texts: string[] = [];
  binaries: Uint8Array[] = [];
  errors: Error[] = [];
  hostReasons: string[] = [];
  openCalls: number = 0;
  helloCalls: number = 0;
  authenticatedCalls: number = 0;
  acceptHello: boolean = true;
  timeoutMs: number = 5000;

  createLink(credential: string, expectedKind: 'invite' | 'resume'): RelayE2eeLink {
    const clientKeyPair: PairedE2EEKeyPair = {
      publicKey: decodeBase64(VECTOR_CLIENT_PUBLIC_KEY_B64),
      secretKey: new Uint8Array(32).fill(0x11)
    };
    const clientNonce = new Uint8Array(32);
    for (let i = 0; i < 32; i++) {
      clientNonce[i] = i;
    }
    const factory: RelayLinkSocketFactory = (
      url: string,
      headers: Record<string, string>,
      events: RelaySocketEvents
    ): RelayLinkSocket => {
      this.url = url;
      this.headers = headers;
      const socket = new FakeLinkSocket(events);
      this.socket = socket;
      return socket;
    };
    const options: RelayE2eeLinkOptions = {
      endpoint: {
        cellUrl: 'https://edge.relay.onorca.dev',
        relayHostId: VECTOR_RELAY_HOST_ID
      },
      credential: credential,
      expectedCredentialKind: expectedKind,
      deviceToken: VECTOR_DEVICE_TOKEN,
      desktopPublicKeyB64: VECTOR_DESKTOP_PUBLIC_KEY_B64,
      clientKeyPair: clientKeyPair,
      clientNonce: clientNonce,
      connectTimeoutMs: this.timeoutMs,
      createSocket: factory,
      onOpen: (): void => {
        this.openCalls += 1;
      },
      onHello: (hello: RelayPhoneHello): boolean => {
        this.helloCalls += 1;
        return this.acceptHello;
      },
      onHostCloseReason: (reason: string): void => {
        this.hostReasons.push(reason);
      },
      onAuthenticated: (): void => {
        this.authenticatedCalls += 1;
      },
      onText: (text: string): void => {
        this.texts.push(text);
      },
      onBinary: (bytes: Uint8Array): void => {
        this.binaries.push(bytes);
      },
      onError: (error: Error): void => {
        this.errors.push(error);
      }
    };
    return new RelayE2eeLink(options);
  }

  requireSocket(): FakeLinkSocket {
    if (this.socket === null) {
      throw new Error('socket was not created');
    }
    return this.socket;
  }
}

function delay(ms: number): Promise<void> {
  return new Promise<void>((resolve) => {
    setTimeout(() => {
      resolve();
    }, ms);
  });
}

async function authenticateForwarded(recorder: LinkRecorder): Promise<RelayE2eeLink> {
  const link = recorder.createLink('invite-tok', 'invite');
  const promise = link.connect();
  const socket = recorder.requireSocket();
  socket.emitOpen();
  socket.emitMessage(INVITE_FORWARDED_HELLO);
  socket.emitMessage(VECTOR_READY_TEXT);
  socket.emitMessage(VECTOR_AUTHENTICATED_FRAME);
  await promise;
  return link;
}

export default function relayE2eeLinkTest() {
  describe('RelayE2eeLink', () => {
    it('completes_invite_flow_and_matches_fixed_vectors', 0, async () => {
      const recorder = new LinkRecorder();
      const link = recorder.createLink('invite-tok', 'invite');
      const connectPromise = link.connect();
      const socket = recorder.requireSocket();
      expect(socket.connectCalls).assertEqual(1);
      expect(recorder.url).assertEqual('wss://edge.relay.onorca.dev/v1/connect/AbCdEfGhIjKlMnOp');
      expect(recorder.headers['authorization']).assertEqual('Bearer invite-tok');
      expect(recorder.headers['x-orca-e2ee-hello']).assertEqual(VECTOR_HELLO_HEADER_B64URL);
      expect(recorder.headers['x-orca-e2ee-hello'].length > 100).assertTrue();

      socket.emitOpen();
      expect(recorder.openCalls).assertEqual(1);
      expect(socket.sent.length).assertEqual(1);
      const auth = JSON.parse(socket.sent[0] as string) as Record<string, Object | null>;
      expect(auth['type']).assertEqual('relay-auth');
      expect(auth['v']).assertEqual(1);
      expect(auth['mode']).assertEqual('connect');
      expect(auth['credential']).assertEqual('invite-tok');

      socket.emitMessage(INVITE_HELLO);
      expect(recorder.helloCalls).assertEqual(1);
      expect(socket.sent.length).assertEqual(2);
      expect(socket.sent[1]).assertEqual(VECTOR_HELLO_TEXT);

      socket.emitMessage(VECTOR_READY_TEXT);
      expect(link.isAuthenticated()).assertFalse();
      expect(socket.sent.length).assertEqual(3);
      expect(socket.sent[2]).assertEqual(VECTOR_AUTH_FRAME);

      socket.emitMessage(VECTOR_AUTHENTICATED_FRAME);
      await connectPromise;
      expect(link.isAuthenticated()).assertTrue();
      expect(recorder.authenticatedCalls).assertEqual(1);
      expect(link.getTranscriptHashB64()).assertEqual(VECTOR_TRANSCRIPT_HASH_B64);
      expect(link.getOriginKind()).assertEqual('edge');

      expect(link.sendText(VECTOR_REQUEST_TEXT)).assertTrue();
      expect(socket.sent.length).assertEqual(4);
      expect(socket.sent[3]).assertEqual(VECTOR_CLIENT_REQUEST_FRAME);

      socket.emitMessage(VECTOR_SERVER_REPLY_FRAME);
      expect(recorder.texts.length).assertEqual(1);
      expect(recorder.texts[0]).assertEqual(VECTOR_REPLY_TEXT);
      expect(recorder.errors.length).assertEqual(0);

      socket.bufferedAmount = 7;
      expect(link.backlogBytes()).assertEqual(7);
      link.close();
      expect(socket.closedCount).assertEqual(1);
      expect(link.sendText(VECTOR_REQUEST_TEXT)).assertFalse();
      expect(link.sendEarlyText(VECTOR_REQUEST_TEXT)).assertFalse();
      expect(link.sendBinary(new Uint8Array([1]))).assertFalse();
      expect(recorder.errors.length).assertEqual(0);
    });

    it('skips_channel_start_when_relay_forwarded_early_hello', 0, async () => {
      const recorder = new LinkRecorder();
      const link = recorder.createLink('invite-tok', 'invite');
      const promise = link.connect();
      const socket = recorder.requireSocket();
      socket.emitOpen();
      socket.emitMessage(INVITE_FORWARDED_HELLO);
      expect(recorder.helloCalls).assertEqual(1);
      expect(socket.sent.length).assertEqual(1);

      socket.emitMessage(VECTOR_READY_TEXT);
      expect(socket.sent.length).assertEqual(2);
      expect(socket.sent[1]).assertEqual(VECTOR_AUTH_FRAME);
      socket.emitMessage(VECTOR_AUTHENTICATED_FRAME);
      await promise;
      expect(link.isAuthenticated()).assertTrue();
    });

    it('rejects_with_typed_outer_error_when_relay_hello_refuses', 0, async () => {
      const recorder = new LinkRecorder();
      const link = recorder.createLink('bad-invite', 'invite');
      const promise = link.connect();
      const socket = recorder.requireSocket();
      socket.emitOpen();
      socket.emitMessage('{"type":"relay-hello","ok":false,"code":4401}');
      expect(socket.sent.length).assertEqual(1);

      let caught: Error | null = null;
      const observed = promise.then(() => null, (error: Error): Error => error);
      socket.emitClose(4401, 'invalid invite');
      caught = await observed;
      expect(caught instanceof RelayOuterError).assertTrue();
      const outer = caught as RelayOuterError;
      expect(outer.code).assertEqual(4401);
      expect(outer.rejectedByRelayHello).assertTrue();
      expect(outer.closeReason).assertEqual('invalid invite');
      expect(outer.originKind).assertEqual('edge');
      expect(isRelayExplicitCredentialRejection(outer)).assertTrue();
      expect(recorder.errors.length).assertEqual(1);
      expect(recorder.errors[0] instanceof RelayOuterError).assertTrue();
      expect(socket.closedCount >= 1).assertTrue();
    });

    it('uses_hello_code_when_close_never_arrives_after_refusal', 0, async () => {
      const recorder = new LinkRecorder();
      const link = recorder.createLink('bad-invite', 'invite');
      const promise = link.connect();
      const socket = recorder.requireSocket();
      socket.emitOpen();
      socket.emitMessage('{"type":"relay-hello","ok":false,"code":4401}');
      const observed = promise.then(() => null, (error: Error): Error => error);
      await delay(320);
      const caught = await observed;
      expect(caught instanceof RelayOuterError).assertTrue();
      const outer = caught as RelayOuterError;
      expect(outer.code).assertEqual(4401);
      expect(outer.rejectedByRelayHello).assertTrue();
      expect(outer.closeReason).assertEqual('');
      expect(recorder.errors.length).assertEqual(1);
    });

    it('rejects_unexpected_credential_kind_and_malformed_hello', 0, async () => {
      const kindRecorder = new LinkRecorder();
      const kindLink = kindRecorder.createLink('resume-tok', 'resume');
      const kindPromise = kindLink.connect();
      const kindSocket = kindRecorder.requireSocket();
      kindSocket.emitOpen();
      kindSocket.emitMessage(INVITE_HELLO);
      let kindMessage = '';
      try {
        await kindPromise;
      } catch (error) {
        kindMessage = (error as Error).message;
      }
      expect(kindMessage).assertEqual('Relay credential resolved as an unexpected credential kind');
      expect(kindSocket.closedCount >= 1).assertTrue();

      const badRecorder = new LinkRecorder();
      const badLink = badRecorder.createLink('invite-tok', 'invite');
      const badPromise = badLink.connect();
      const badSocket = badRecorder.requireSocket();
      badSocket.emitOpen();
      badSocket.emitMessage('{"type":"relay-hello","ok":true,"credentialKind":"invite",' +
        '"leaseExpiresAt":1,"extra":true}');
      let badMessage = '';
      try {
        await badPromise;
      } catch (error) {
        badMessage = (error as Error).message;
      }
      expect(badMessage).assertEqual('Invalid relay hello');

      const binaryRecorder = new LinkRecorder();
      const binaryLink = binaryRecorder.createLink('invite-tok', 'invite');
      const binaryPromise = binaryLink.connect();
      const binarySocket = binaryRecorder.requireSocket();
      binarySocket.emitOpen();
      binarySocket.emitMessage(new ArrayBuffer(8));
      let binaryMessage = '';
      try {
        await binaryPromise;
      } catch (error) {
        binaryMessage = (error as Error).message;
      }
      expect(binaryMessage).assertEqual('Expected plaintext relay hello');

      const rejectRecorder = new LinkRecorder();
      rejectRecorder.acceptHello = false;
      const rejectLink = rejectRecorder.createLink('invite-tok', 'invite');
      const rejectPromise = rejectLink.connect();
      const rejectSocket = rejectRecorder.requireSocket();
      rejectSocket.emitOpen();
      rejectSocket.emitMessage(INVITE_HELLO);
      let rejectMessage = '';
      try {
        await rejectPromise;
      } catch (error) {
        rejectMessage = (error as Error).message;
      }
      expect(rejectMessage).assertEqual('Relay hello rejected by client');
      expect(rejectSocket.sent.length).assertEqual(1);
    });

    it('reports_typed_close_after_authenticated', 0, async () => {
      const offlineRecorder = new LinkRecorder();
      const offlineLink = await authenticateForwarded(offlineRecorder);
      const offlineSocket = offlineRecorder.requireSocket();
      offlineSocket.emitClose(4404, 'host offline');
      expect(offlineRecorder.errors.length).assertEqual(1);
      expect(offlineRecorder.errors[0] instanceof RelayOuterError).assertTrue();
      const offline = offlineRecorder.errors[0] as RelayOuterError;
      expect(offline.code).assertEqual(4404);
      expect(offline.rejectedByRelayHello).assertFalse();
      expect(offline.closeReason).assertEqual('host offline');
      expect(isRelayHostOffline(offline)).assertTrue();
      expect(offlineLink.isAuthenticated()).assertTrue();

      const signedOutRecorder = new LinkRecorder();
      await authenticateForwarded(signedOutRecorder);
      const signedOutSocket = signedOutRecorder.requireSocket();
      signedOutSocket.emitClose(1000, 'signed-out');
      expect(signedOutRecorder.hostReasons.length).assertEqual(1);
      expect(signedOutRecorder.hostReasons[0]).assertEqual('signed-out');
      const signedOut = signedOutRecorder.errors[0] as RelayOuterError;
      expect(signedOut.code).assertEqual(1000);
      expect(signedOut.closeReason).assertEqual('signed-out');

      const graceRecorder = new LinkRecorder();
      await authenticateForwarded(graceRecorder);
      const graceSocket = graceRecorder.requireSocket();
      graceSocket.emitError(new Error('socket reset'));
      graceSocket.emitClose(4503, 'draining');
      expect(graceRecorder.errors.length).assertEqual(1);
      const draining = graceRecorder.errors[0] as RelayOuterError;
      expect(draining.code).assertEqual(4503);
      expect(draining.closeReason).assertEqual('draining');
    });

    it('rejects_transport_error_without_close_after_grace_and_timeout', 0, async () => {
      const errorRecorder = new LinkRecorder();
      const errorLink = errorRecorder.createLink('invite-tok', 'invite');
      const errorPromise = errorLink.connect();
      const errorSocket = errorRecorder.requireSocket();
      errorSocket.emitOpen();
      errorSocket.emitError(new Error('reset'));
      const observed = errorPromise.then(() => null, (error: Error): Error => error);
      await delay(320);
      const caught = await observed;
      expect(caught instanceof RelayOuterError).assertTrue();
      expect((caught as RelayOuterError).code).assertEqual(1006);
      expect((caught as RelayOuterError).closeReason).assertEqual('');

      const timeoutRecorder = new LinkRecorder();
      timeoutRecorder.timeoutMs = 25;
      const timeoutLink = timeoutRecorder.createLink('invite-tok', 'invite');
      const timeoutPromise = timeoutLink.connect();
      timeoutRecorder.requireSocket().emitOpen();
      let timeoutMessage = '';
      try {
        await timeoutPromise;
      } catch (error) {
        timeoutMessage = (error as Error).message;
      }
      expect(timeoutMessage).assertEqual('Relay connection timeout');
      expect(timeoutRecorder.errors.length).assertEqual(1);
    });
  });
}
