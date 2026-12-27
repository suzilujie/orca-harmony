// E2EE v2 host simulator that reuses orca's own DesktopMobileE2EEV2Session.
// It exists only to verify an independent client implementation (probe-v2.mjs) against the
// official host-side session code before a real orca host is available.
// Run from orca-harmony/ with NODE_PATH pointing at tools/protocol-probe/node_modules:
//   bun tools/protocol-probe/host-sim-v2.ts [port]
import nacl from 'tweetnacl'
import { WebSocketServer, type WebSocket } from 'ws'
import { DesktopMobileE2EEV2Session } from '../../src/main/runtime/rpc/mobile/e2ee/mobile-e2ee-v2-desktop-session'

const port = Number(process.argv[2] ?? process.env.PORT ?? 6769)
const token = 'mock-device-token'

const serverKeyPair = nacl.box.keyPair()
console.log(`[host-sim-v2] listening on ws://127.0.0.1:${port}`)
console.log(`[host-sim-v2] server public key (base64): ${Buffer.from(serverKeyPair.publicKey).toString('base64')}`)

const worktrees = [
  { worktreeId: 'repo-1::/sim/wt-1', branch: 'main', path: '/sim/wt-1', liveTerminalCount: 0 },
  { worktreeId: 'repo-2::/sim/wt-2', branch: 'feature/sim-2', path: '/sim/wt-2', liveTerminalCount: 1 }
]
const repos = [
  { id: 'repo-1', name: 'orca', path: '/sim/orca' },
  { id: 'repo-2', name: 'dashboard', path: '/sim/dashboard' }
]

type Conn = {
  session: DesktopMobileE2EEV2Session | null
  authenticated: boolean
}

const wss = new WebSocketServer({ port })

wss.on('connection', (ws: WebSocket) => {
  const conn: Conn = { session: null, authenticated: false }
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
      const ok =
        msg.type === 'e2ee_auth' &&
        msg.v === 2 &&
        msg.transcriptHashB64 === conn.session.transcriptHashB64 &&
        msg.deviceToken === token
      if (!ok) {
        ws.close(4401, 'unauthorized')
        return
      }
      conn.authenticated = true
      ws.send(
        conn.session.sealText(
          JSON.stringify({
            type: 'e2ee_authenticated',
            v: 2,
            transcriptHashB64: conn.session.transcriptHashB64
          })
        )
      )
      console.log('[host-sim-v2] authenticated')
      return
    }

    const id = String(msg.id ?? '')
    const method = String(msg.method ?? '')
    console.log(`[host-sim-v2] ${method} (id: ${id})`)
    let result: unknown = null
    let error: { code: string; message: string } | null = null
    if (msg.deviceToken !== token) {
      error = { code: 'unauthorized', message: 'bad device token' }
    } else if (method === 'worktree.ps') {
      result = { worktrees }
    } else if (method === 'repo.list') {
      result = { repos }
    } else {
      error = { code: 'method_not_found', message: `unknown method ${method}` }
    }
    const response = error
      ? { id, ok: false, error }
      : { id, ok: true, result, _meta: { runtimeId: 'host-sim-v2' } }
    ws.send(conn.session.sealText(JSON.stringify(response)))
  })

  ws.on('close', () => console.log('[host-sim-v2] client disconnected'))
})
