// E2EE v2 host simulator that reuses orca's own DesktopMobileE2EEV2Session and the real
// host-side auth validation / capability store / compressed-frame gating, so capability
// negotiation (transport.compressed-frames.v1) is exercised with official code.
// It exists only to verify an independent client implementation (probe-v2.mjs, harmony)
// against the official host-side logic before a packaged orca desktop host is available.
// Run from orca-harmony/ with NODE_PATH pointing at tools/protocol-probe/node_modules:
//   bun tools/protocol-probe/host-sim-v2.ts [port]
import nacl from 'tweetnacl'
import { WebSocketServer, type WebSocket } from 'ws'
import { DesktopMobileE2EEV2Session } from '../../src/main/runtime/rpc/mobile/e2ee/mobile-e2ee-v2-desktop-session'
import { authenticateMobileE2EE } from '../../src/main/runtime/rpc/mobile/e2ee/mobile-e2ee-auth-validation'
import { RuntimeClientCapabilities } from '../../src/main/runtime/rpc/callers/runtime-client-capabilities'
import { compressMobileE2EEV2Item } from '../../src/main/runtime/rpc/mobile/e2ee/mobile-e2ee-v2-compressed-frame'
import type { DesktopMobileE2EEV2OutboundItem } from '../../src/main/runtime/rpc/mobile/e2ee/mobile-e2ee-v2-desktop-outbound'
import {
  encodeTerminalStreamFrame,
  encodeTerminalStreamJson,
  encodeTerminalStreamText,
  TerminalStreamOpcode
} from '../../src/shared/terminal/stream/terminal-stream-protocol'

const port = Number(process.argv[2] ?? process.env.PORT ?? 6769)
const token = 'mock-device-token'
const fixedSecretHex = process.env.ORCA_HOST_SIM_SECRET_HEX
// Integration testing only: close the connection right after replying to terminal.send,
// so a client's reconnect + resubscribe path is exercised after its first-round operations finish.
const dropAfterTerminalSend = process.env.ORCA_HOST_SIM_DROP_AFTER_TERMINAL_SEND === '1'

const serverKeyPair = fixedSecretHex
  ? nacl.box.keyPair.fromSecretKey(Buffer.from(fixedSecretHex, 'hex'))
  : nacl.box.keyPair()
console.log(`[host-sim-v2] listening on ws://127.0.0.1:${port}`)
console.log(`[host-sim-v2] server public key (base64): ${Buffer.from(serverKeyPair.publicKey).toString('base64')}`)

// Large enough that worktree.ps JSON passes COMPRESSED_FRAME_MIN_BYTES (1024) and shrinks under gzip.
const worktrees = Array.from({ length: 24 }, (_, index) => ({
  worktreeId: `repo-${index % 4}::/sim/wt-${index}`,
  branch: `feature/sim-${index}-long-branch-name-for-compression`,
  path: `/sim/workspaces/project-${index % 4}/worktrees/feature-${index}-long-directory-name`,
  liveTerminalCount: index % 3
}))
const repos = [
  { id: 'repo-1', name: 'orca', path: '/sim/orca' },
  { id: 'repo-2', name: 'dashboard', path: '/sim/dashboard' }
]

type Conn = {
  session: DesktopMobileE2EEV2Session | null
  authenticated: boolean
  capabilities: RuntimeClientCapabilities
}

function sendItem(conn: Conn, ws: WebSocket, item: DesktopMobileE2EEV2OutboundItem): void {
  if (!conn.session) {
    return
  }
  if (item.kind === 'text') {
    ws.send(conn.session.sealText(item.plaintext))
    return
  }
  ws.send(conn.session.sealBinary(item.plaintext), { binary: true })
}

function sendStreamingJson(conn: Conn, ws: WebSocket, id: string, result: unknown): void {
  const text = JSON.stringify({ id, ok: true, streaming: true, result })
  sendItem(conn, ws, compressMobileE2EEV2Item({ kind: 'text', plaintext: text }, conn.capabilities.current))
}

function sendTerminalFrame(conn: Conn, ws: WebSocket, frame: Uint8Array): void {
  const item = compressMobileE2EEV2Item({ kind: 'binary', plaintext: frame }, conn.capabilities.current, {
    compressible: true
  })
  sendItem(conn, ws, item)
}

function terminalStreamFrame(
  opcode: TerminalStreamOpcode,
  streamId: number,
  seq: number,
  payload: Uint8Array
): Uint8Array {
  return encodeTerminalStreamFrame({ opcode, streamId, seq, payload })
}

// Mirrors the host binary terminal stream: subscribed opener frame, scrollback snapshot, resize, live output, end.
function runTerminalSubscribe(conn: Conn, ws: WebSocket, id: string): void {
  const streamId = 7
  sendStreamingJson(conn, ws, id, {
    type: 'subscribed',
    streamId,
    lines: ['host-sim boot banner'],
    truncated: false,
    cols: 80,
    rows: 24,
    displayMode: 'auto',
    seq: 1,
    outputAck: true,
    streamToken: 'host-sim-output-token-1'
  })
  sendTerminalFrame(
    conn,
    ws,
    terminalStreamFrame(
      TerminalStreamOpcode.SnapshotStart,
      streamId,
      1,
      encodeTerminalStreamJson({ kind: 'scrollback', cols: 80, rows: 24, cwd: '/sim/workspaces', truncated: false })
    )
  )
  sendTerminalFrame(
    conn,
    ws,
    terminalStreamFrame(
      TerminalStreamOpcode.SnapshotChunk,
      streamId,
      1,
      encodeTerminalStreamText('snapshot line from host-sim\n')
    )
  )
  sendTerminalFrame(conn, ws, terminalStreamFrame(TerminalStreamOpcode.SnapshotEnd, streamId, 1, new Uint8Array()))
  sendTerminalFrame(
    conn,
    ws,
    terminalStreamFrame(TerminalStreamOpcode.Resized, streamId, 2, encodeTerminalStreamJson({ cols: 100, rows: 30 }))
  )
  sendTerminalFrame(
    conn,
    ws,
    terminalStreamFrame(
      TerminalStreamOpcode.Output,
      streamId,
      1,
      encodeTerminalStreamText('live output from host-sim\n')
    )
  )
  sendStreamingJson(conn, ws, id, { type: 'end' })
  console.log(`[host-sim-v2] terminal.subscribe streamId=${streamId} (id: ${id}) sent opener, snapshot, resized, output, end`)
}

const wss = new WebSocketServer({ port })

wss.on('connection', (ws: WebSocket) => {
  const conn: Conn = { session: null, authenticated: false, capabilities: new RuntimeClientCapabilities() }
  console.log('[host-sim-v2] client connected')

  ws.on('message', (data, isBinary) => {
    if (isBinary) {
      console.log('[host-sim-v2] binary frame ignored')
      return
    }
    const text = data.toString()
    if (!conn.session) {
      let hello: unknown
      try {
        hello = JSON.parse(text)
      } catch {
        ws.close(4400, 'bad_hello')
        return
      }
      const session = DesktopMobileE2EEV2Session.create({
        hello,
        serverSecretKey: serverKeyPair.secretKey,
        expectedContext: { transport: 'direct' }
      })
      if (!session) {
        ws.close(4400, 'hello_rejected')
        return
      }
      conn.session = session
      ws.send(JSON.stringify(session.ready))
      console.log('[host-sim-v2] v2 handshake accepted, sent e2ee_ready')
      return
    }

    const plaintext = conn.session.openText(text)
    if (plaintext === null) {
      console.log('[host-sim-v2] failed to decrypt frame')
      ws.close(4400, 'bad_frame')
      return
    }
    const msg = JSON.parse(plaintext) as Record<string, unknown>
    if (!conn.authenticated) {
      // Official host validation: enforces the v2 key set, reads clientCapabilities on direct
      // transport via hostReadsTokenCapabilities('direct'), rejects unknown keys otherwise.
      const auth = authenticateMobileE2EE({
        plaintext,
        v2Session: conn.session,
        transport: 'direct',
        resolveDevice: (deviceToken) => (deviceToken === token ? { deviceToken: token, scope: 'runtime' } : null)
      })
      if (!auth.ok) {
        console.log(`[host-sim-v2] auth rejected: ${auth.code}`)
        ws.close(4401, 'unauthorized')
        return
      }
      conn.authenticated = true
      conn.capabilities.replace(auth.clientCapabilities)
      console.log(`[host-sim-v2] authenticated; clientCapabilities=${JSON.stringify(conn.capabilities.current)}`)
      sendItem(conn, ws, {
        kind: 'text',
        plaintext: JSON.stringify({
          type: 'e2ee_authenticated',
          v: 2,
          transcriptHashB64: conn.session.transcriptHashB64
        })
      })
      return
    }

    const id = String(msg.id ?? '')
    const method = String(msg.method ?? '')
    console.log(`[host-sim-v2] ${method} (id: ${id})`)
    let result: unknown = null
    let error: { code: string; message: string } | null = null
    let dropAfterReply = false
    if (msg.deviceToken !== token) {
      error = { code: 'unauthorized', message: 'bad device token' }
    } else if (method === 'worktree.ps') {
      result = { worktrees }
    } else if (method === 'repo.list') {
      result = { repos }
    } else if (method === 'terminal.subscribe') {
      runTerminalSubscribe(conn, ws, id)
      return
    } else if (method === 'terminal.unsubscribe') {
      result = null
    } else if (method === 'terminal.send') {
      const params = (msg.params ?? {}) as Record<string, unknown>
      const handle = String(params.terminal ?? '')
      const text = typeof params.text === 'string' ? params.text : ''
      const bytesWritten = Buffer.byteLength(text, 'utf8')
      console.log(
        `[host-sim-v2] terminal.send terminal=${handle} bytes=${bytesWritten} text=${JSON.stringify(text)}`
      )
      result = { send: { handle, accepted: true, bytesWritten } }
      dropAfterReply = dropAfterTerminalSend
    } else if (method === 'terminal.ackOutput') {
      const params = (msg.params ?? {}) as Record<string, unknown>
      console.log(
        `[host-sim-v2] terminal.ackOutput token=${String(params.streamToken ?? '')} units=${String(params.units ?? '')}`
      )
      result = { credited: true }
    } else if (method === 'terminal.list') {
      result = {
        terminals: [
          {
            handle: 'term-1',
            worktreeId: 'repo-0::/sim/wt-0',
            branch: 'main',
            title: 'zsh',
            paneTitle: '构建终端',
            connected: true,
            writable: true,
            preview: '$ '
          }
        ],
        totalCount: 1,
        truncated: false
      }
    } else if (method === 'git.status') {
      result = {
        branch: 'main',
        entries: [
          { path: 'src/main.ts', status: 'modified', area: 'unstaged', added: 2, removed: 1 },
          { path: 'docs/new.md', status: 'added', area: 'untracked' }
        ]
      }
    } else if (method === 'git.diff') {
      result = {
        kind: 'text',
        originalContent: 'line1\nline2\n',
        modifiedContent: 'line1\nline two\nline3\n',
        originalIsBinary: false,
        modifiedIsBinary: false
      }
    } else if (method === 'notifications.subscribe') {
      sendStreamingJson(conn, ws, id, { type: 'ready', subscriptionId: 'notif-sim-1', epoch: 'epoch-1' })
      sendStreamingJson(conn, ws, id, {
        type: 'notification',
        source: 'agent-task-complete',
        notificationId: 'n-1',
        title: '构建完成',
        body: 'host-sim notification'
      })
      console.log(`[host-sim-v2] notifications.subscribe ready + notification sent (id: ${id})`)
      return
    } else if (method === 'notifications.unsubscribe') {
      result = { unsubscribed: true }
    } else {
      error = { code: 'method_not_found', message: `unknown method ${method}` }
    }
    const response = error
      ? { id, ok: false, error }
      : { id, ok: true, result, _meta: { runtimeId: 'host-sim-v2' } }
    const textReply = JSON.stringify(response)
    // Official outbound gating: gzip only when the client advertised transport.compressed-frames.v1,
    // the text is at least 1024 bytes, and gzip + 6-byte header is actually smaller.
    const item = compressMobileE2EEV2Item({ kind: 'text', plaintext: textReply }, conn.capabilities.current)
    console.log(
      `[host-sim-v2] reply ${method} bytes=${Buffer.byteLength(textReply, 'utf8')} compressed=${item.kind === 'binary'}`
    )
    sendItem(conn, ws, item)
    if (dropAfterReply) {
      console.log('[host-sim-v2] dropping connection after terminal.send reply')
      setTimeout(() => {
        ws.close(4001, 'sim drop after terminal send')
      }, 50)
    }
  })

  ws.on('close', () => console.log('[host-sim-v2] client disconnected'))
})
