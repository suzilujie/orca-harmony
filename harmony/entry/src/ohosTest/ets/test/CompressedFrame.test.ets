import { describe, it, expect } from '@ohos/hypium';
import { encodeUtf8 } from '../../../main/ets/common/e2ee/e2ee-codec';
import {
  COMPRESSED_FRAME_HEADER_BYTES,
  CompressedFrameHeader,
  MAX_COMPRESSED_BINARY_BYTES,
  MAX_COMPRESSED_TEXT_BYTES,
  inflateCompressedFrame,
  readCompressedFrameHeader
} from '../../../main/ets/common/e2ee/e2ee-compressed-frame';
import { PairedE2EEKeyPair } from '../../../main/ets/common/e2ee/e2ee-x25519';
import { HARMONY_PAIRED_E2EE_PRIMITIVES } from '../../../main/ets/common/e2ee/paired-e2ee-primitives';
import { createPairedE2EEV2ClientHandshake } from '../../../main/ets/common/e2ee/e2ee-v2-handshake';
import {
  PairedE2EEV2InflatedFrame,
  PairedE2EEV2PhysicalChannel,
  PairedE2EEV2Socket
} from '../../../main/ets/common/e2ee/e2ee-v2-physical-channel';
import {
  ALICE_PRIVATE_HEX,
  ALICE_PUBLIC_HEX,
  BINARY_FRAME_HEX,
  BOB_PUBLIC_B64,
  CHINESE_TEXT_FRAME_HEX,
  EMPTY_TEXT_FRAME_HEX,
  HOST_AUTH_ACK_B64,
  HOST_READY_JSON,
  HOST_SEALED_BINARY_COMPRESSED_HEX,
  HOST_SEALED_TEXT_COMPRESSED_HEX,
  RANDOM_BINARY_FRAME_HEX,
  SMALL_TEXT_FRAME_HEX,
  STORED_TEXT_FRAME_HEX,
  TEXT_FRAME_HEX,
  binaryPayload,
  bytesEqual,
  bytesToArrayBuffer,
  chinesePayload,
  copyOf,
  errorMessageOf,
  hexToBytes,
  randomishPayload,
  repeatByte,
  setClaimLength,
  smallTextPayload,
  storedTextPayload,
  textPayload
} from './CompressedFrameFixtures';

class ChannelFakeSocket implements PairedE2EEV2Socket {
  readonly OPEN: number = 1;
  readyState: number = 1;
  bufferedAmount: number = 0;
  readonly sent: string[] = [];

  send(frame: string | Uint8Array): void {
    if (typeof frame === 'string') {
      this.sent.push(frame);
    }
  }
}

export default function compressedFrameTest() {
  describe('CompressedFrame', () => {
    it('inflates_text_and_chinese_text_frames', 0, () => {
      const text: PairedE2EEV2InflatedFrame | null = inflateCompressedFrame(hexToBytes(TEXT_FRAME_HEX));
      expect(text !== null && text.kind === 'text' && text.text === textPayload()).assertTrue();
      const chinese: PairedE2EEV2InflatedFrame | null = inflateCompressedFrame(
        hexToBytes(CHINESE_TEXT_FRAME_HEX)
      );
      expect(chinese !== null && chinese.kind === 'text' && chinese.text === chinesePayload()).assertTrue();
    });

    it('inflates_binary_frames_including_stored_blocks', 0, () => {
      const binary: PairedE2EEV2InflatedFrame | null = inflateCompressedFrame(hexToBytes(BINARY_FRAME_HEX));
      expect(binary !== null && binary.bytes !== undefined).assertTrue();
      if (binary !== null && binary.bytes !== undefined) {
        expect(binary.kind).assertEqual('binary');
        expect(bytesEqual(binary.bytes, binaryPayload())).assertTrue();
      }
      const randomish: PairedE2EEV2InflatedFrame | null = inflateCompressedFrame(
        hexToBytes(RANDOM_BINARY_FRAME_HEX)
      );
      expect(randomish !== null && randomish.bytes !== undefined).assertTrue();
      if (randomish !== null && randomish.bytes !== undefined) {
        expect(bytesEqual(randomish.bytes, randomishPayload())).assertTrue();
      }
    });

    it('inflates_fixed_huffman_stored_and_empty_text_frames', 0, () => {
      const small: PairedE2EEV2InflatedFrame | null = inflateCompressedFrame(hexToBytes(SMALL_TEXT_FRAME_HEX));
      expect(small !== null && small.text === smallTextPayload()).assertTrue();
      const stored: PairedE2EEV2InflatedFrame | null = inflateCompressedFrame(
        hexToBytes(STORED_TEXT_FRAME_HEX)
      );
      expect(stored !== null && stored.text === storedTextPayload()).assertTrue();
      const empty: PairedE2EEV2InflatedFrame | null = inflateCompressedFrame(hexToBytes(EMPTY_TEXT_FRAME_HEX));
      expect(empty !== null && empty.kind === 'text' && empty.text === '').assertTrue();
    });

    it('returns_null_for_frames_that_are_not_compressed', 0, () => {
      expect(inflateCompressedFrame(new Uint8Array(0)) === null).assertTrue();
      expect(inflateCompressedFrame(hexToBytes('74010203040506')) === null).assertTrue();
      expect(inflateCompressedFrame(hexToBytes('7a01c405')) === null).assertTrue();
      const unknownKind = copyOf(hexToBytes(SMALL_TEXT_FRAME_HEX));
      unknownKind[1] = 3;
      expect(readCompressedFrameHeader(unknownKind) === null).assertTrue();
      expect(inflateCompressedFrame(unknownKind) === null).assertTrue();
    });

    it('reads_frame_header_fields', 0, () => {
      const header: CompressedFrameHeader | null = readCompressedFrameHeader(hexToBytes(TEXT_FRAME_HEX));
      expect(header !== null).assertTrue();
      if (header !== null) {
        expect(header.payloadKind).assertEqual('text');
        expect(header.inflatedByteLength).assertEqual(encodeUtf8(textPayload()).length);
        expect(header.gzipped.length).assertEqual(hexToBytes(TEXT_FRAME_HEX).length - COMPRESSED_FRAME_HEADER_BYTES);
      }
    });

    it('rejects_claims_above_the_size_caps', 0, () => {
      const textFrame = copyOf(hexToBytes(TEXT_FRAME_HEX));
      setClaimLength(textFrame, MAX_COMPRESSED_TEXT_BYTES + 1);
      expect(errorMessageOf(() => inflateCompressedFrame(textFrame))).assertEqual(
        'Compressed frame claims ' + (MAX_COMPRESSED_TEXT_BYTES + 1) + ' bytes'
      );
      const binaryFrame = copyOf(hexToBytes(BINARY_FRAME_HEX));
      setClaimLength(binaryFrame, MAX_COMPRESSED_BINARY_BYTES + 1);
      expect(errorMessageOf(() => inflateCompressedFrame(binaryFrame))).assertEqual(
        'Compressed frame claims ' + (MAX_COMPRESSED_BINARY_BYTES + 1) + ' bytes'
      );
    });

    it('rejects_declared_length_mismatch_and_output_overflow', 0, () => {
      const longerClaim = copyOf(hexToBytes(SMALL_TEXT_FRAME_HEX));
      setClaimLength(longerClaim, 38);
      expect(errorMessageOf(() => inflateCompressedFrame(longerClaim))).assertEqual(
        'Compressed frame inflated to an unexpected length'
      );
      const shorterClaim = copyOf(hexToBytes(SMALL_TEXT_FRAME_HEX));
      setClaimLength(shorterClaim, 10);
      expect(errorMessageOf(() => inflateCompressedFrame(shorterClaim))).assertEqual(
        'Gzip stream exceeds output limit'
      );
    });

    it('rejects_corrupt_truncated_and_trailing_gzip_data', 0, () => {
      const frame = hexToBytes(TEXT_FRAME_HEX);
      expect(errorMessageOf(() => inflateCompressedFrame(frame.slice(0, frame.length - 3)))).assertEqual(
        'Gzip stream truncated'
      );
      expect(errorMessageOf(() => inflateCompressedFrame(frame.slice(0, 60))) !== '').assertTrue();

      const trailing = new Uint8Array(hexToBytes(SMALL_TEXT_FRAME_HEX).length + 1);
      trailing.set(hexToBytes(SMALL_TEXT_FRAME_HEX));
      trailing[trailing.length - 1] = 0;
      expect(errorMessageOf(() => inflateCompressedFrame(trailing))).assertEqual(
        'Gzip trailing bytes after member'
      );

      const badCrc = copyOf(hexToBytes(SMALL_TEXT_FRAME_HEX));
      badCrc[badCrc.length - 8] ^= 0x01;
      expect(errorMessageOf(() => inflateCompressedFrame(badCrc))).assertEqual('Gzip CRC32 mismatch');

      const badSize = copyOf(hexToBytes(SMALL_TEXT_FRAME_HEX));
      badSize[badSize.length - 1] ^= 0x01;
      expect(errorMessageOf(() => inflateCompressedFrame(badSize))).assertEqual('Gzip size mismatch');
    });

    it('rejects_bad_gzip_headers', 0, () => {
      const badMagic = copyOf(hexToBytes(SMALL_TEXT_FRAME_HEX));
      badMagic[6] = 0x00;
      expect(errorMessageOf(() => inflateCompressedFrame(badMagic))).assertEqual('Gzip bad magic');
      const badMethod = copyOf(hexToBytes(SMALL_TEXT_FRAME_HEX));
      badMethod[8] = 7;
      expect(errorMessageOf(() => inflateCompressedFrame(badMethod))).assertEqual(
        'Gzip unsupported compression method'
      );
      const badFlags = copyOf(hexToBytes(SMALL_TEXT_FRAME_HEX));
      badFlags[9] = 0x20;
      expect(errorMessageOf(() => inflateCompressedFrame(badFlags))).assertEqual(
        'Gzip reserved header flags set'
      );
      expect(errorMessageOf(() => inflateCompressedFrame(hexToBytes(SMALL_TEXT_FRAME_HEX).slice(0, 17)))).assertEqual(
        'Gzip stream too short'
      );
    });

    it('dispatches_inflated_frames_through_physical_channel', 0, () => {
      const socket = new ChannelFakeSocket();
      const texts: string[] = [];
      const binaries: Uint8Array[] = [];
      const errors: Error[] = [];
      let authenticated = false;
      const keyPair: PairedE2EEKeyPair = {
        publicKey: hexToBytes(ALICE_PUBLIC_HEX),
        secretKey: hexToBytes(ALICE_PRIVATE_HEX)
      };
      const handshake = createPairedE2EEV2ClientHandshake({
        primitives: HARMONY_PAIRED_E2EE_PRIMITIVES,
        hostPublicKeyB64: BOB_PUBLIC_B64,
        transport: 'direct',
        clientNonce: repeatByte(2, 32),
        clientKeyPair: keyPair
      });
      const channel = new PairedE2EEV2PhysicalChannel({
        handshake: handshake,
        socket: socket,
        credential: { kind: 'token', deviceToken: 'token' },
        decodeBinary: (raw: ArrayBuffer): Uint8Array | null => new Uint8Array(raw),
        inflateFrame: (frame: Uint8Array): PairedE2EEV2InflatedFrame | null => inflateCompressedFrame(frame),
        onAuthenticated: () => {
          authenticated = true;
        },
        onText: (text: string) => {
          texts.push(text);
        },
        onBinary: (bytes: Uint8Array) => {
          binaries.push(bytes);
        },
        onError: (error: Error) => {
          errors.push(error);
        }
      });
      channel.start();
      channel.handleMessage(HOST_READY_JSON);
      channel.handleMessage(HOST_AUTH_ACK_B64);
      expect(authenticated).assertTrue();
      channel.handleMessage(bytesToArrayBuffer(hexToBytes(HOST_SEALED_TEXT_COMPRESSED_HEX)));
      expect(texts.length).assertEqual(1);
      expect(texts[0]).assertEqual(textPayload());
      expect(binaries.length).assertEqual(0);
      channel.handleMessage(bytesToArrayBuffer(hexToBytes(HOST_SEALED_BINARY_COMPRESSED_HEX)));
      expect(binaries.length).assertEqual(1);
      if (binaries.length === 1) {
        expect(bytesEqual(binaries[0], binaryPayload())).assertTrue();
      }
      expect(errors.length).assertEqual(0);
      channel.dispose();
    });
  });
}
