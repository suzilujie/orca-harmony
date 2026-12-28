import { describe, it, expect } from '@ohos/hypium';
import { TerminalStreamBinding } from '../../../main/ets/common/terminal/terminal-binding';
import { TerminalViewModel } from '../../../main/ets/common/terminal/terminal-view-model';
import { TerminalOutputAck } from '../../../main/ets/common/terminal/terminal-output-ack';

interface AckCall {
  token: string;
  units: number;
}

function event(json: string): Object {
  return JSON.parse(json) as Object;
}

function visibleText(vm: TerminalViewModel): string {
  const rows = vm.getVisibleRows();
  let text = '';
  for (let i = 0; i < rows.length; i++) {
    for (let j = 0; j < rows[i].runs.length; j++) {
      text += rows[i].runs[j].text;
    }
    text += '|';
  }
  return text;
}

export default function terminalBindingTest() {
  describe('TerminalStreamBinding', () => {
    it('applies_snapshot_resize_and_data_to_view_model', 0, () => {
      const vm = new TerminalViewModel({ cols: 20, rows: 4, viewportRows: 24 });
      const binding = new TerminalStreamBinding(vm);
      binding.handleEvent(event('{"type":"subscribed","streamId":7,"cols":80,"rows":24}'));
      binding.handleEvent(event('{"type":"scrollback","streamId":7,"cols":80,"rows":24,"serialized":"snapshot line\\r\\n"}'));
      expect(vm.getCols()).assertEqual(80);
      expect(vm.getRows()).assertEqual(24);
      expect(visibleText(vm).indexOf('snapshot line') >= 0).assertTrue();

      binding.handleEvent(event('{"type":"data","streamId":7,"chunk":"second line"}'));
      expect(visibleText(vm).indexOf('second line') >= 0).assertTrue();

      binding.handleEvent(event('{"type":"resized","streamId":7,"cols":100,"rows":30}'));
      expect(vm.getCols()).assertEqual(100);
      expect(vm.getRows()).assertEqual(30);

      binding.handleEvent(event('{"type":"error","streamId":7,"message":"boom"}'));
      expect(binding.getLastError()).assertEqual('boom');
      expect(binding.getLastError() === 'boom').assertTrue();
    });

    it('forwards_data_units_to_output_ack', 0, async () => {
      const calls: AckCall[] = [];
      const ack = new TerminalOutputAck({
        send: (streamToken: string, units: number): Promise<void> => {
          calls.push({ token: streamToken, units: units });
          return Promise.resolve();
        },
        batchUnits: 5,
        delayMs: 10
      });
      const vm = new TerminalViewModel({ cols: 20, rows: 4, viewportRows: 4 });
      const binding = new TerminalStreamBinding(vm, ack);
      binding.handleEvent(event('{"type":"subscribed","streamToken":"tok-1","outputAck":true}'));
      expect(ack.hasToken()).assertTrue();
      binding.handleEvent(event('{"type":"data","chunk":"hello"}'));
      expect(calls.length).assertEqual(1);
      expect(calls[0].token).assertEqual('tok-1');
      expect(calls[0].units).assertEqual(5);
      expect(visibleText(vm).indexOf('hello') >= 0).assertTrue();
      ack.dispose();
    });
  });
}
