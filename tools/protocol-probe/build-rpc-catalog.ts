// Build docs/harmony/mobile-rpc-catalog.html from the runtime's own phone route map.
// Run from orca-harmony/:  bun tools/protocol-probe/build-rpc-catalog.ts
import { writeFileSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { MOBILE_RPC_METHOD_ROUTES } from '../../src/main/runtime/rpc/server/runtime-rpc-mobile-method-routing'

const here = dirname(fileURLToPath(import.meta.url))
const outFile = join(here, '..', '..', 'docs', 'harmony', 'mobile-rpc-catalog.html')

const ROUTE_LABELS: Record<string, string> = {
  'execution-host': '执行主机',
  'paired-desktop': '配对桌面主机',
  'default-scope-host': '默认主机'
}

const DOMAIN_LABELS: Record<string, string> = {
  agent: '智能体',
  agentActivity: '智能体活动',
  agentCliUpdate: '智能体 CLI 更新',
  agentSessionAttachment: '会话附件',
  agentTeams: '智能体团队',
  aiVault: '历史会话库',
  artifacts: '产物',
  automation: '自动化',
  browser: '内置浏览器',
  clipboard: '剪贴板',
  connector: '连接器',
  diagnostics: '诊断',
  files: '文件',
  folderWorkspace: '文件夹工作区',
  git: 'Git',
  github: 'GitHub',
  gitlab: 'GitLab',
  host: '主机',
  hostedReview: '托管评审',
  jira: 'Jira',
  linear: 'Linear',
  linkPreview: '链接预览',
  managedServer: '托管服务器',
  markdown: 'Markdown',
  mcpServers: 'MCP 服务器',
  mobileRelay: '云端中继',
  mobileWeb: '移动 Web',
  nativeChat: '原生聊天',
  notifications: '通知',
  orchestration: '编排',
  orcaAccount: 'Orca 账号',
  pairing: '配对',
  pairedServerAsks: '配对服务器请求',
  preflight: '前置检查',
  project: '项目',
  projectGroup: '项目组',
  projectHostSetup: '项目主机设置',
  repo: '仓库',
  runtime: '运行时事件',
  session: '会话与标签',
  settings: '设置',
  sharedBots: '共享 bot',
  skills: '技能',
  speech: '语音',
  ssh: 'SSH',
  stats: '统计',
  status: '状态',
  updater: '更新',
  worktree: '工作树'
}

const entries = [...MOBILE_RPC_METHOD_ROUTES.entries()].sort(([a], [b]) => a.localeCompare(b))
const byDomain = new Map<string, Array<{ method: string; route: string }>>()
for (const [method, route] of entries) {
  const domain = method.split('.')[0] ?? method
  const list = byDomain.get(domain) ?? []
  list.push({ method, route })
  byDomain.set(domain, list)
}

const routeCounts = new Map<string, number>()
for (const [, route] of entries) routeCounts.set(route, (routeCounts.get(route) ?? 0) + 1)

const domains = [...byDomain.entries()].sort(
  (a, b) => b[1].length - a[1].length || a[0].localeCompare(b[0])
)

const escapeHtml = (value: string) =>
  value.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;')

const tocItems = domains
  .map(
    ([domain, list]) =>
      `    <li><a href="#dom-${escapeHtml(domain)}">${escapeHtml(DOMAIN_LABELS[domain] ?? domain)}（${list.length}）</a></li>`
  )
  .join('\n')

const summaryRows = domains
  .map(
    ([domain, list]) =>
      `      <tr><td><a href="#dom-${escapeHtml(domain)}">${escapeHtml(DOMAIN_LABELS[domain] ?? domain)}</a></td><td><code>${escapeHtml(domain)}</code></td><td>${list.length}</td></tr>`
  )
  .join('\n')

const sections = domains
  .map(([domain, list]) => {
    const rows = list
      .map(
        (item, index) =>
          `      <tr><td>${index + 1}</td><td><code>${escapeHtml(item.method)}</code></td><td>${escapeHtml(ROUTE_LABELS[item.route] ?? item.route)}</td></tr>`
      )
      .join('\n')
    return `  <section>
    <h2 id="dom-${escapeHtml(domain)}">${escapeHtml(DOMAIN_LABELS[domain] ?? domain)}（${escapeHtml(domain)}，${list.length} 个）</h2>
    <table>
      <thead><tr><th>序号</th><th>方法</th><th>路由</th></tr></thead>
      <tbody>
${rows}
      </tbody>
    </table>
  </section>`
  })
  .join('\n\n')

const routeSummary = [...routeCounts.entries()]
  .map(([route, count]) => `${escapeHtml(ROUTE_LABELS[route] ?? route)} ${count} 个`)
  .join('，')

const html = `<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Orca 手机端可调用接口清单</title>
<style>
:root {
  color-scheme: dark;
  --bg: #0f172a;
  --surface: #1e293b;
  --surface-3: #334155;
  --border: #334155;
  --stroke: #475569;
  --text: #c9d1d9;
  --muted: #94a3b8;
  --dim: #64748b;
  --title: #e6edf3;
  --accent: #58a6ff;
  --code-bg: #0b1220;
}
* { box-sizing: border-box; }
html { scroll-behavior: smooth; }
body { margin: 0; background: var(--bg); color: var(--text); font-family: "Segoe UI", "Microsoft YaHei", "PingFang SC", system-ui, sans-serif; font-size: 16px; line-height: 1.7; }
.layout { max-width: 1100px; margin: 0 auto; padding: 36px 24px 88px; }
@media (min-width: 1320px) { .layout { padding-right: 300px; } }
.doc-header { border-bottom: 2px solid var(--border); padding-bottom: 16px; margin-bottom: 24px; }
.doc-header h1 { margin: 0 0 8px; font-size: 26px; color: var(--title); }
.meta { color: var(--muted); font-size: 14px; margin: 0; }
h2 { margin-top: 34px; padding-left: 12px; border-left: 4px solid var(--accent); border-bottom: 1px solid var(--border); padding-bottom: 6px; font-size: 19px; color: var(--title); scroll-margin-top: 16px; }
p { margin: 10px 0; }
a { color: var(--accent); text-decoration: none; }
a:hover { text-decoration: underline; }
code { font-family: Consolas, "Cascadia Code", monospace; font-size: 14px; color: #e6edf3; background: #0b1220; padding: 1px 5px; }
table { width: 100%; border-collapse: collapse; margin: 12px 0; font-size: 14px; }
th, td { border: 1px solid var(--border); padding: 7px 10px; text-align: left; }
th { background: var(--surface-3); color: var(--title); font-weight: 600; }
td { background: var(--surface); }
.card { background: var(--surface); border-left: 4px solid var(--accent); padding: 12px 16px; margin: 14px 0; }
.note { color: var(--muted); font-size: 14px; }
.toc { position: fixed; top: 20px; right: 20px; width: 236px; max-height: calc(100vh - 40px); overflow-y: auto; background: var(--surface); border: 1px solid var(--border); padding: 12px 14px; font-size: 13px; line-height: 1.85; }
.toc-title { color: var(--title); font-weight: 700; margin-bottom: 4px; }
.toc ol { margin: 0; padding-left: 18px; }
.toc a { color: var(--muted); }
.toc a:hover { color: var(--title); }
@media (max-width: 900px) {
  .toc { position: static; width: auto; max-height: none; margin-bottom: 20px; }
  .layout { padding: 20px 16px 60px; }
}
@media print {
  :root { --bg: #ffffff; --surface: #f5f5f5; --surface-3: #e5e5e5; --border: #cccccc; --stroke: #999999; --text: #111111; --muted: #333333; --title: #000000; --accent: #0b4f9c; --code-bg: #f3f3f3; }
  body { background: #ffffff; color: #111111; -webkit-print-color-adjust: exact; print-color-adjust: exact; }
  .toc { display: none; }
  .layout { padding: 0 12px; max-width: none; }
  code { color: #111111; }
}
</style>
</head>
<body>
<nav class="toc" aria-label="目录">
  <div class="toc-title">目录</div>
  <ol>
    <li><a href="#summary">概览</a></li>
${tocItems}
  </ol>
</nav>

<div class="layout">
  <header class="doc-header">
    <h1>Orca 手机端可调用接口清单</h1>
    <p class="meta">v0.1 · 由 <code>MOBILE_RPC_METHOD_ROUTES</code> 自动生成 · 2026-12-27</p>
  </header>

  <h2 id="summary">概览</h2>
  <div class="card">
    <p>手机端可调用的 RPC 方法共 <strong>${entries.length}</strong> 个；按路由分布：${routeSummary}。</p>
  </div>
  <p class="note">生成方式：运行 <code>bun tools/protocol-probe/build-rpc-catalog.ts</code>。来源为 <code>src/main/runtime/rpc/server/runtime-rpc-mobile-method-routing.ts</code> 汇总的 <code>MOBILE_RPC_METHOD_ROUTES</code>（包含 <code>DECLARED_RPC_CALLERS</code> 中 phone 非 refused 的方法与手写白名单）。路由含义：执行主机表示在选定的工作机器上执行，配对桌面主机表示落在配对时的那台桌面，默认主机表示跟随目标主机或桌面默认主机。</p>
  <table>
    <thead><tr><th>领域</th><th>前缀</th><th>方法数</th></tr></thead>
    <tbody>
${summaryRows}
    </tbody>
  </table>

${sections}
</div>
</body>
</html>
`

writeFileSync(outFile, html, 'utf8')
console.log(`wrote ${outFile} (${entries.length} methods, ${domains.length} domains)`)
