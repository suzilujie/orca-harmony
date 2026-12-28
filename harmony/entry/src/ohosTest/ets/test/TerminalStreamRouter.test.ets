import { describe, it, expect } from '@ohos/hypium';
import {
  TERMINAL_OPCODE_ERROR,
  TERMINAL_OPCODE_METADATA,
  TERMINAL_OPCODE_OUTPUT,
  TERMINAL_OPCODE_OUTPUT_SPAN,
  TERMINAL_OPCODE_RESIZED,
  TERMINAL_OPCODE_SNAPSHOT_CHUNK,
  TERMINAL_OPCODE_SNAPSHOT_END,
  TERMINAL_OPCODE_SNAPSHOT_START,
  TerminalStreamFrame,
  encodeTerminalStreamFrame,
  encodeTerminalStreamJson,
  encodeTerminalStreamText
} from '../../../main/ets/common/terminal/terminal-stream-protocol';
import {
  TerminalStreamEvent,
  TerminalStreamRouter
} from '../../../main/ets/common/terminal/terminal-stream-router';

interface MetaFields {
  kind?: string;
  data?: string;
  cols?: number;
  rows?: number;
  cwd?: string;
  shell?: string;
  truncated?: boolean;
  dataLength?: number;
}

function streamFrame(opcode: number, streamId: number, payload: Uint8Array): Uint8Array {
  const frame: TerminalStreamFrame = { opcode: opcode, streamId: streamId, seq: 1, flags: 0, payload: payload };
  return encodeTerminalStreamFrame(frame);
}

function jsonFrame(opcode: number, streamId: number, value: MetaFields): Uint8Array {
  return streamFrame(opcode, streamId, encodeTerminalStreamJson(value));
}

function textFrame(opcode: number, streamId: number, text: string): Uint8Array {
  return streamFrame(opcode, streamId, encodeTerminalStreamText(text));
}

function registerCollector(router: TerminalStreamRouter, streamId: number): TerminalStreamEvent[] {
  const events: TerminalStreamEvent[] = [];
  router.register(streamId, (event: TerminalStreamEvent): void => {
    events.push(event);
  });
  return events;
}

export default function terminalStreamRouterTest() {
  describe('TerminalStreamRouter', () => {
    it('emits_data_events_for_output_text', 0, () => {
      const router = new TerminalStreamRouter();
      const events = registerCollector(router, 7);
      router.handle(textFrame(TERMINAL_OPCODE_OUTPUT, 7, 'hello 终端\n'));
      expect(events.length).assertEqual(1);
      expect(events[0].type).assertEqual('data');
      expect(events[0].streamId).assertEqual(7);
      expect(events[0].chunk).assertEqual('hello 终端\n');
    });

    it('treats_output_span_with_data_as_output_text', 0, () => {
      const router = new TerminalStreamRouter();
      const events = registerCollector(router, 7);
      router.handle(jsonFrame(TERMINAL_OPCODE_OUTPUT_SPAN, 7, { data: 'span text' }));
      expect(events.length).assertEqual(1);
      expect(events[0].type).assertEqual('data');
      expect(events[0].chunk).assertEqual('span text');
    });

    it('assembles_snapshot_chunks_into_scrollback', 0, () => {
      const router = new TerminalStreamRouter();
      const events = registerCollector(router, 3);
      router.handle(jsonFrame(TERMINAL_OPCODE_SNAPSHOT_START, 3, {
        kind: 'scrollback',
        cols: 80,
        rows: 24,
        cwd: '/sim/work',
        truncated: false
      }));
      expect(events.length).assertEqual(0);
      router.handle(textFrame(TERMINAL_OPCODE_SNAPSHOT_CHUNK, 3, 'line one\n'));
      router.handle(textFrame(TERMINAL_OPCODE_SNAPSHOT_CHUNK, 3, '第二行\n'));
      router.handle(streamFrame(TERMINAL_OPCODE_SNAPSHOT_END, 3, new Uint8Array(0)));
      expect(events.length).assertEqual(1);
      expect(events[0].type).assertEqual('scrollback');
      expect(events[0].serialized).assertEqual('line one\n第二行\n');
      expect(events[0].cols).assertEqual(80);
      expect(events[0].rows).assertEqual(24);
      expect(events[0].cwd).assertEqual('/sim/work');
      expect(events[0].truncated).assertEqual(false);
      if (events[0].fields !== undefined) {
        expect(events[0].fields['kind']).assertEqual('scrollback');
      } else {
        expect('snapshot fields missing').assertEqual('present');
      }
    });

    it('labels_resized_snapshots_and_resized_frames', 0, () => {
      const router = new TerminalStreamRouter();
      const events = registerCollector(router, 4);
      router.handle(jsonFrame(TERMINAL_OPCODE_SNAPSHOT_START, 4, { kind: 'resized', cols: 100, rows: 30 }));
      router.handle(textFrame(TERMINAL_OPCODE_SNAPSHOT_CHUNK, 4, 'after resize'));
      router.handle(streamFrame(TERMINAL_OPCODE_SNAPSHOT_END, 4, new Uint8Array(0)));
      expect(events.length).assertEqual(1);
      expect(events[0].type).assertEqual('resized');
      expect(events[0].serialized).assertEqual('after resize');
      expect(events[0].cols).assertEqual(100);
      expect(events[0].rows).assertEqual(30);

      router.handle(jsonFrame(TERMINAL_OPCODE_RESIZED, 4, { cols: 120, rows: 40 }));
      expect(events.length).assertEqual(2);
      expect(events[1].type).assertEqual('resized');
      expect(events[1].cols).assertEqual(120);
      expect(events[1].rows).assertEqual(40);
      expect(events[1].serialized === undefined).assertTrue();
    });

    it('reports_metadata_and_error_frames', 0, () => {
      const router = new TerminalStreamRouter();
      const events = registerCollector(router, 5);
      router.handle(jsonFrame(TERMINAL_OPCODE_METADATA, 5, { cwd: '/tmp', shell: 'bash' }));
      expect(events.length).assertEqual(1);
      expect(events[0].type).assertEqual('metadata');
      expect(events[0].cwd).assertEqual('/tmp');
      router.handle(textFrame(TERMINAL_OPCODE_ERROR, 5, 'terminal gone'));
      expect(events.length).assertEqual(2);
      expect(events[1].type).assertEqual('error');
      expect(events[1].message).assertEqual('terminal gone');
    });

    it('reports_unreadable_frames_once_per_stream', 0, () => {
      const router = new TerminalStreamRouter();
      const events = registerCollector(router, 9);
      const unknown = textFrame(TERMINAL_OPCODE_OUTPUT, 9, 'x');
      unknown[2] = 21;
      router.handle(unknown);
      router.handle(unknown);
      router.handle(jsonFrame(TERMINAL_OPCODE_OUTPUT_SPAN, 9, { dataLength: 5 }));
      expect(events.length).assertEqual(1);
      expect(events[0].type).assertEqual('error');
      expect(events[0].message).assertEqual('Unsupported terminal stream frame (opcode 21)');
    });

    it('ignores_frames_for_unknown_streams_and_orphan_chunks', 0, () => {
      const router = new TerminalStreamRouter();
      const events = registerCollector(router, 1);
      router.handle(textFrame(TERMINAL_OPCODE_OUTPUT, 99, 'nobody listens'));
      router.handle(textFrame(TERMINAL_OPCODE_SNAPSHOT_CHUNK, 1, 'orphan chunk'));
      router.handle(streamFrame(TERMINAL_OPCODE_SNAPSHOT_END, 1, new Uint8Array(0)));
      router.handle(new Uint8Array([0x74, 1, 2, 3]));
      expect(events.length).assertEqual(0);
      expect(router.hasListener(1)).assertTrue();
      router.unregister(1);
      expect(router.hasListener(1)).assertFalse();
      router.handle(textFrame(TERMINAL_OPCODE_OUTPUT, 1, 'after unregister'));
      expect(events.length).assertEqual(0);
    });
  });
}
