import { describe, it, expect } from '@ohos/hypium';
import {
  describeSchedule,
  formatLocalTime,
  parseAutomationList
} from '../../../main/ets/common/automation/automation-models';
import { parseFilePaths, parseFilePreview } from '../../../main/ets/common/files/file-models';

interface SummaryFixture {
  lastRunStatus: string | null;
  lastRunAt: number | null;
}

interface OwnerItemFixture {
  automationId: string;
  usageSummary: SummaryFixture | null;
}

interface AutomationFixture {
  id: string;
  name: string;
  prompt: string;
  agentId: string;
  enabled: boolean;
  rrule: string;
  timezone: string;
  nextRunAt: number;
  workspaceMode: string;
}

interface AutomationListFixture {
  automations: AutomationFixture[];
  items: OwnerItemFixture[];
}

interface FileEntryFixture {
  relativePath: string;
}

interface FilesListFixture {
  files: FileEntryFixture[];
}

interface FilePreviewFixture {
  content: string;
  truncated: boolean;
  isBinary: boolean;
}

export default function automationAndFilesTest() {
  describe('AutomationModels', () => {
    it('pairs_single_owner_and_ignores_duplicates', 0, () => {
      const first: AutomationFixture = {
        id: 'a1', name: '日报', prompt: '写总结', agentId: 'claude', enabled: true,
        rrule: 'FREQ=DAILY', timezone: 'Asia/Shanghai', nextRunAt: 1700000000000, workspaceMode: 'existing'
      };
      const second: AutomationFixture = {
        id: 'a2', name: '周报', prompt: '汇总', agentId: 'codex', enabled: false,
        rrule: '', timezone: 'Asia/Shanghai', nextRunAt: 0, workspaceMode: 'existing'
      };
      const summary: SummaryFixture = { lastRunStatus: 'ok', lastRunAt: 1699990000000 };
      const other: SummaryFixture = { lastRunStatus: 'failed', lastRunAt: 1699980000000 };
      const items: OwnerItemFixture[] = [
        { automationId: 'a1', usageSummary: summary },
        { automationId: 'a1', usageSummary: other }
      ];
      const fixture: AutomationListFixture = { automations: [first, second], items: items };
      const rows = parseAutomationList(fixture);
      expect(rows.length).assertEqual(2);
      expect(rows[0].name).assertEqual('日报');
      expect(rows[0].agentId).assertEqual('claude');
      expect(rows[0].enabled).assertTrue();
      expect(rows[0].hasOwner).assertFalse();
      expect(rows[1].hasOwner).assertFalse();
      expect(parseAutomationList(null).length).assertEqual(0);
    });

    it('reads_single_owner_summary', 0, () => {
      const one: AutomationFixture = {
        id: 'a1', name: '日报', prompt: '写总结', agentId: 'claude', enabled: true,
        rrule: 'FREQ=WEEKLY', timezone: 'Asia/Shanghai', nextRunAt: 1700000000000, workspaceMode: 'existing'
      };
      const summary: SummaryFixture = { lastRunStatus: 'ok', lastRunAt: 1699990000000 };
      const fixture: AutomationListFixture = {
        automations: [one],
        items: [{ automationId: 'a1', usageSummary: summary }]
      };
      const rows = parseAutomationList(fixture);
      expect(rows.length).assertEqual(1);
      expect(rows[0].hasOwner).assertTrue();
      expect(rows[0].lastRunStatus).assertEqual('ok');
      expect(rows[0].lastRunAt).assertEqual(1699990000000);
    });

    it('formats_local_time_and_schedule_labels', 0, () => {
      expect(formatLocalTime(0)).assertEqual('—');
      const local = formatLocalTime(1700000000000);
      expect(local.length).assertEqual(16);
      expect(describeSchedule('')).assertEqual('手动触发');
      expect(describeSchedule('FREQ=HOURLY;INTERVAL=2')).assertEqual('每小时');
      expect(describeSchedule('FREQ=DAILY')).assertEqual('每天');
      expect(describeSchedule('FREQ=WEEKLY;BYDAY=MO')).assertEqual('每周');
      expect(describeSchedule('FREQ=MONTHLY')).assertEqual('每月');
      expect(describeSchedule('CUSTOM-RULE-VERY-LONG-NAME-0123456789').length).assertEqual(25);
    });
  });

  describe('FilesModels', () => {
    it('reads_relative_paths_and_skips_invalid', 0, () => {
      const entry: FileEntryFixture = { relativePath: 'README.md' };
      const fixture: FilesListFixture = { files: [entry] };
      const paths = parseFilePaths(fixture);
      expect(paths.length).assertEqual(1);
      expect(paths[0]).assertEqual('README.md');
      expect(parseFilePaths(null).length).assertEqual(0);
      expect(parseFilePaths('nope').length).assertEqual(0);
    });

    it('reads_preview_flags_and_missing_optional_fields', 0, () => {
      const textPreview: FilePreviewFixture = { content: 'hello', truncated: true, isBinary: false };
      const text = parseFilePreview(textPreview);
      expect(text.content).assertEqual('hello');
      expect(text.truncated).assertTrue();
      expect(text.isBinary).assertFalse();
      const empty = parseFilePreview(null);
      expect(empty.content).assertEqual('');
      expect(empty.truncated).assertFalse();
      expect(empty.isBinary).assertFalse();
    });
  });
}
