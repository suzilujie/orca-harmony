import { describe, it, expect } from '@ohos/hypium';
import {
  TERMINAL_OPCODE_OUTPUT,
  TERMINAL_STREAM_HEADER_BYTES,
  TERMINAL_STREAM_JSON_MAX_BYTES,
  TerminalStreamFrame,
  decodeTerminalStreamFrame,
  decodeTerminalStreamJson,
  decodeTerminalStreamText,
  encodeTerminalStreamFrame,
  encodeTerminalStreamJson,
  encodeTerminalStreamText,
  readTerminalStreamFrameId
} from '../../../main/ets/common/terminal/terminal-stream-protocol';

interface ScrollbackMeta {
  kind: string;
  cols: number;
  rows: number;
  truncated: boolean;
}

function hexToBytes(hex: string): Uint8Array {
  const out = new Uint8Array(hex.length / 2);
  for (let i = 0; i < out.length; i++) {
    out[i] = parseInt(hex.substring(i * 2, i * 2 + 2), 16);
  }
  return out;
}

function sampleFrame(): Uint8Array {
  return encodeTerminalStreamFrame({
    opcode: TERMINAL_OPCODE_OUTPUT,
    streamId: 0x01020304,
    seq: 0x100000005,
    flags: 2,
    payload: encodeTerminalStreamText('hi')
  });
}

export default function terminalStreamProtocolTest() {
  describe('TerminalStreamProtocol', () => {
    it('encodes_and_decodes_the_shared_frame_layout', 0, () => {
      const frame = sampleFrame();
      expect(frame.length).assertEqual(TERMINAL_STREAM_HEADER_BYTES + 2);
      expect(frame[0]).assertEqual(0x74);
      expect(frame[1]).assertEqual(1);
      expect(frame[2]).assertEqual(1);
      expect(frame[3]).assertEqual(2);
      expect(frame[4]).assertEqual(0x04);
      expect(frame[5]).assertEqual(0x03);
      expect(frame[6]).assertEqual(0x02);
      expect(frame[7]).assertEqual(0x01);
      expect(frame[8]).assertEqual(0x01);
      expect(frame[12]).assertEqual(0x05);
      expect(frame[16]).assertEqual(0x68);
      expect(frame[17]).assertEqual(0x69);

      const decoded = decodeTerminalStreamFrame(frame);
      expect(decoded !== null).assertTrue();
      if (decoded !== null) {
        expect(decoded.opcode).assertEqual(1);
        expect(decoded.streamId).assertEqual(0x01020304);
        expect(decoded.seq).assertEqual(0x100000005);
        expect(decoded.flags).assertEqual(2);
        expect(encodeTerminalStreamText('hi').length).assertEqual(decoded.payload.length);
      }
      expect(readTerminalStreamFrameId(frame)).assertEqual(0x01020304);
    });

    it('rejects_malformed_or_foreign_frames', 0, () => {
      const frame = sampleFrame();
      expect(decodeTerminalStreamFrame(frame.subarray(0, 15)) === null).assertTrue();
      expect(decodeTerminalStreamFrame(hexToBytes('7401c4050000')) === null).assertTrue();
      const wrongKind = frame.slice();
      wrongKind[0] = 0x75;
      expect(decodeTerminalStreamFrame(wrongKind) === null).assertTrue();
      const wrongVersion = frame.slice();
      wrongVersion[1] = 2;
      expect(decodeTerminalStreamFrame(wrongVersion) === null).assertTrue();
      const unknownOpcode = frame.slice();
      unknownOpcode[2] = 21;
      expect(decodeTerminalStreamFrame(unknownOpcode) === null).assertTrue();
      const zeroOpcode = frame.slice();
      zeroOpcode[2] = 0;
      expect(decodeTerminalStreamFrame(zeroOpcode) === null).assertTrue();
      expect(readTerminalStreamFrameId(frame.subarray(0, 12)) === null).assertTrue();
      const foreign = new Uint8Array(20);
      foreign[0] = 0x7a;
      foreign[1] = 1;
      expect(readTerminalStreamFrameId(foreign) === null).assertTrue();
    });

    it('round_trips_json_metadata_payloads', 0, () => {
      const meta: ScrollbackMeta = { kind: 'scrollback', cols: 80, rows: 24, truncated: false };
      const payload = encodeTerminalStreamJson(meta);
      const parsed = decodeTerminalStreamJson(payload) as Record<string, Object | null> | null;
      expect(parsed !== null).assertTrue();
      if (parsed !== null) {
        expect(parsed['kind']).assertEqual('scrollback');
        expect(parsed['cols']).assertEqual(80);
        expect(parsed['truncated']).assertEqual(false);
      }
      expect(decodeTerminalStreamJson(encodeTerminalStreamText('{not json')) === null).assertTrue();
      expect(decodeTerminalStreamJson(new Uint8Array(TERMINAL_STREAM_JSON_MAX_BYTES + 1)) === null).assertTrue();
    });

    it('round_trips_utf8_text_payloads', 0, () => {
      const text = '终端输出 ok\n第二行';
      const bytes = encodeTerminalStreamText(text);
      expect(decodeTerminalStreamText(bytes)).assertEqual(text);
      const frame: TerminalStreamFrame = {
        opcode: 1,
        streamId: 1,
        seq: 0,
        flags: 0,
        payload: bytes
      };
      const decoded = decodeTerminalStreamFrame(encodeTerminalStreamFrame(frame));
      expect(decoded !== null && decodeTerminalStreamText(decoded.payload) === text).assertTrue();
    });
  });
}
