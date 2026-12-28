import { describe, it, expect } from '@ohos/hypium';
import {
  LocalNotificationContent,
  parseNotificationEvent
} from '../../../main/ets/common/notify/notification-models';
import { NotificationFeed, NotificationSink } from '../../../main/ets/common/notify/notification-feed';
import { DirectRpcClient } from '../../../main/ets/common/rpc/direct-rpc-client';
import {
  PairedHost as OfferHostAlias
} from '../../../main/ets/common/store/pairing-store';
import { PairingOffer } from '../../../main/ets/common/pairing/pairing-code';
import { hostFromPairingOffer } from '../../../main/ets/common/session/offer-adapter';

class FakeTransport {
  sent: string[] = [];

  sendText(plaintext: string): boolean {
    this.sent.push(plaintext);
    return true;
  }
}

class RecordingSink implements NotificationSink {
  items: LocalNotificationContent[] = [];

  publish(content: LocalNotificationContent): void {
    this.items.push(content);
  }
}

export default function notificationFeedTest() {
  describe('NotificationModels', () => {
    it('parses_notification_and_ignores_control_frames', 0, () => {
      const content = parseNotificationEvent(JSON.parse(
        '{"type":"notification","source":"terminal-bell","notificationId":"n-1",' +
        '"title":"  构建   完成 ","body":"job   done\\n next"}'
      ) as Object);
      expect(content !== null).assertTrue();
      if (content !== null) {
        expect(content.title).assertEqual('构建 完成');
        expect(content.body).assertEqual('job done next');
        expect(content.source).assertEqual('terminal-bell');
        expect(content.id).assertEqual('n-1');
      }
      expect(parseNotificationEvent(JSON.parse('{"type":"ready"}') as Object) === null).assertTrue();
      expect(parseNotificationEvent(JSON.parse('{"type":"notification","title":""}') as Object) === null).assertTrue();
    });
  });

  describe('NotificationFeed', () => {
    it('subscribes_and_publishes_notifications_on_events', 0, () => {
      const transport = new FakeTransport();
      const rpc = new DirectRpcClient({
        sendText: (plaintext: string): boolean => transport.sendText(plaintext),
        deviceToken: 'tok',
        requestTimeoutMs: 500
      });
      const sink = new RecordingSink();
      const feed = new NotificationFeed(rpc, sink);
      feed.start();
      expect(transport.sent.length).assertEqual(1);
      expect(transport.sent[0]).assertEqual(
        '{"id":"harmony-1","deviceToken":"tok","method":"notifications.subscribe",' +
        '"params":{"includeDesktopSuppressed":true}}'
      );
      rpc.handleText(
        '{"id":"harmony-1","streaming":true,"ok":true,"result":{"type":"notification",' +
        '"source":"agent-task-complete","title":"任务完成","body":"all green"}}'
      );
      rpc.handleText(
        '{"id":"harmony-1","streaming":true,"ok":true,"result":{"type":"dismiss","notificationId":"x"}}'
      );
      expect(sink.items.length).assertEqual(1);
      expect(sink.items[0].title).assertEqual('任务完成');
      expect(feed.getReceivedCount()).assertEqual(2);
      feed.start();
      expect(transport.sent.length).assertEqual(1);
      feed.stop();
      rpc.dispose();
      expect(feed.getReceivedCount()).assertEqual(2);
    });
  });

  describe('OfferAdapter', () => {
    it('maps_direct_and_relay_offers_and_rejects_bad_endpoint', 0, () => {
      const offer: PairingOffer = {
        v: 2,
        endpoint: 'ws://192.168.1.20:6769',
        deviceToken: 'tok',
        publicKeyB64: 'pk'
      };
      const outcome = hostFromPairingOffer(offer, 1234);
      expect(outcome.host !== null).assertTrue();
      expect(outcome.error === null).assertTrue();
      if (outcome.host !== null) {
        const hostRef: OfferHostAlias = outcome.host;
        expect(hostRef.endpoint).assertEqual('ws://192.168.1.20:6769');
        expect(hostRef.pairedDeviceId).assertEqual('');
        expect(hostRef.savedAt).assertEqual(1234);
      }
      const badEndpoint: PairingOffer = {
        v: 2,
        endpoint: 'http://192.168.1.20:6769',
        deviceToken: 'tok',
        publicKeyB64: 'pk'
      };
      const bad = hostFromPairingOffer(badEndpoint);
      expect(bad.host === null).assertTrue();
      expect(bad.error !== null).assertTrue();
      const relayOffer: PairingOffer = {
        v: 2,
        endpoint: 'wss://relay.example',
        deviceToken: 'tok',
        publicKeyB64: 'pk',
        relay: {
          v: 1,
          directorUrl: 'https://director.example',
          cellUrl: 'https://cell.example',
          assignmentEpoch: 1,
          relayHostId: 'h1',
          inviteToken: 'i1',
          e2eeFraming: 2,
          inviteExpiresAt: 9999999999999
        }
      };
      const relayOutcome = hostFromPairingOffer(relayOffer, 1234);
      expect(relayOutcome.error === null).assertTrue();
      expect(relayOutcome.host !== null).assertTrue();
      if (relayOutcome.host !== null) {
        expect(relayOutcome.host.relay !== undefined).assertTrue();
        expect(relayOutcome.host.relayInvite !== undefined).assertTrue();
        if (relayOutcome.host.relay !== undefined && relayOutcome.host.relayInvite !== undefined) {
          expect(relayOutcome.host.relay.cellUrl).assertEqual('https://cell.example');
          expect(relayOutcome.host.relayInvite.token).assertEqual('i1');
          expect(relayOutcome.host.relayInvite.expiresAt).assertEqual(9999999999999);
        }
      }
    });
  });
}
