import { describe, it, expect } from '@ohos/hypium';
import {
  describeSchedule,
  formatLocalTime,
  parseAutomationList
} from '../../../main/ets/common/automation/automation-models';
import {
  BINARY_FILE_NOTICE,
  describeFileReadError,
  parseFileImagePreview,
  parseFilePaths,
  parseFilePreview,
  PDF_FILE_NOTICE
} from '../../../main/ets/common/files/file-models';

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

interface FileImagePreviewFixture {
  content: string;
  isBinary: boolean;
  isImage: boolean;
  mimeType: string;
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

    it('maps_file_read_refusal_codes_to_chinese', 0, () => {
      expect(describeFileReadError('binary_file')).assertEqual(BINARY_FILE_NOTICE);
      expect(describeFileReadError(' Binary_File ')).assertEqual(BINARY_FILE_NOTICE);
      expect(describeFileReadError('file_too_large')).assertEqual('文件过大，不在手机上预览');
      expect(describeFileReadError('permission denied')).assertEqual('读取失败：permission denied');
      expect(describeFileReadError('')).assertEqual('读取失败');
    });

    it('classifies_read_preview_results', 0, () => {
      const png: FileImagePreviewFixture = {
        content: 'iVBORw0KGgo=', isBinary: true, isImage: true, mimeType: 'image/png'
      };
      const image = parseFileImagePreview(png);
      expect(image.kind).assertEqual('image');
      expect(image.base64).assertEqual('iVBORw0KGgo=');
      expect(image.mimeType).assertEqual('image/png');
      const pdfFixture: FileImagePreviewFixture = {
        content: 'JVBERi0=', isBinary: true, isImage: true, mimeType: 'application/pdf'
      };
      const pdf = parseFileImagePreview(pdfFixture);
      expect(pdf.kind).assertEqual('pdf');
      expect(PDF_FILE_NOTICE).assertEqual('PDF 文件，不在手机上预览');
      const unknownBinary: FileImagePreviewFixture = {
        content: '', isBinary: true, isImage: false, mimeType: ''
      };
      expect(parseFileImagePreview(unknownBinary).kind).assertEqual('binary');
      const imageWithoutMime: FileImagePreviewFixture = {
        content: 'AAAA', isBinary: true, isImage: true, mimeType: ''
      };
      expect(parseFileImagePreview(imageWithoutMime).kind).assertEqual('binary');
      const plain: FileImagePreviewFixture = {
        content: 'hello', isBinary: false, isImage: false, mimeType: ''
      };
      const text = parseFileImagePreview(plain);
      expect(text.kind).assertEqual('text');
      expect(text.text).assertEqual('hello');
      expect(parseFileImagePreview(null).kind).assertEqual('binary');
    });
  });
}
