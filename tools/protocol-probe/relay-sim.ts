// Relay cell + director simulator for integration testing the HarmonyOS relay connection.
// Verifies the real upgrade headers (Authorization, x-orca-e2ee-hello), relay-auth frame,
// strict relay-hello / relay-moved output, and then drives the official host-side
// DesktopMobileE2EEV2Session over the same socket (simulating a cell splice to a host).
// It only verifies the phone's outer relay prelude, E2EE auth and pairing.getEndpoints /
// pairing.provisionRelay / ping RPCs; it is not a production relay implementation.
// Run from orca-harmony/tools/protocol-probe:
//   bun relay-sim.ts [port]
import nacl from 'tweetnacl'
import crypto from 'node:crypto'
import { WebSocketServer, type WebSocket, type RawData } from 'ws'
import { DesktopMobileE2EEV2Session } from '../../src/main/runtime/rpc/mobile/e2ee/mobile-e2ee-v2-desktop-session'

const port = Number(process.argv[2] ?? process.env.PORT ?? 6770)
const relayHostId = 'AbCdEfGhIjKlMnOp'
const inviteToken = 'relay-invite-test'
const directorToken = 'director-invite'
// Matches the Harmony live test's deterministic 32 random bytes 0..31.
const resumeToken = 'AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8'
const resumeTokenHash = crypto.createHash('sha256').update(resumeToken, 'utf8').digest('base64url')
const deviceToken = 'relay-device-token'
const secretKey = new Uint8Array(32).fill(0x22)
const serverKeys = nacl.box.keyPair.fromSecretKey(secretKey)
const desktopPublicKeyB64 = Buffer.from(serverKeys.publicKey).toString('base64')
const directorMovedCell = 'https://relay-c2.onorca.dev'
const directorAssignmentEpoch = 7
const reservedRelayEndpoint = {
  v: 1,
  directorUrl: 'https://director.relay.onorca.dev',
  cellUrl: 'https://relay-c2.onorca.dev',
  assignmentEpoch: 7,
  relayHostId,
  e2eeFraming: 2 as const
}
const committedInstalls = new Map<string, Record<string, unknown>>()
const resumeExpiresAt = Date.now() + 30 * 24 * 60 * 60 * 1000
const leaseExpiresAt = () => Date.now() + 10 * 60 * 1000

type Conn = {
  ws: WebSocket
  credential: string | null
  e2eeHelloForwarded: boolean
  session: DesktopMobileE2EEV2Session | null
  authenticated: boolean
  closed: boolean
}

function log(message: string): void {
  console.log(`[relay-sim] ${message}`)
}

function sendJson(ws: WebSocket, value: unknown): void {
  ws.send(JSON.stringify(value))
}

function sendPlainOrEncrypted(conn: Conn, plaintext: string): void {
  if (conn.session) {
    conn.ws.send(conn.session.sealText(plaintext))
  } else {
    conn.ws.send(plaintext)
  }
}

function handleRpc(conn: Conn, raw: string): void {
  const message = JSON.parse(raw) as {
    id?: string
    method?: string
    params?: Record<string, unknown>
    deviceToken?: string
  }
  if (typeof message.id !== 'string' || typeof message.method !== 'string') {
    log('invalid rpc frame')
    return
  }
  const params = message.params ?? {}
  log(`rpc ${message.method} id=${message.id} params=${JSON.stringify(params)}`)
  if (message.deviceToken !== undefined && message.deviceToken !== deviceToken) {
    sendPlainOrEncrypted(conn, JSON.stringify({ id: message.id, ok: false, error: { code: 'unauthorized' } }))
    return
  }
  let result: unknown = null
  if (message.method === 'pairing.getEndpoints') {
    const installReqId = typeof params.installReqId === 'string' ? params.installReqId : null
    const resumeConfirmReqId = typeof params.resumeConfirmReqId === 'string' ? params.resumeConfirmReqId : null
    const response: Record<string, unknown> = { v: 1, relay: reservedRelayEndpoint }
    if (installReqId !== null) {
      const installed = committedInstalls.get(installReqId)
      if (installed) {
        response.installStatus = { v: 1, reqId: installReqId, state: 'committed', result: installed }
      } else {
        response.installStatus = { v: 1, reqId: installReqId, state: 'not-found' }
      }
    }
    if (resumeConfirmReqId !== null) {
      response.resumeConfirmation = {
        v: 1,
        reqId: resumeConfirmReqId,
        currentVersion: 1,
        acceptedAs: 'current',
        renewed: true,
        resumeExpiresAt
      }
      log(`resume confirmed reqId=${resumeConfirmReqId}`)
    }
    result = response
  } else if (message.method === 'pairing.provisionRelay') {
    const reqId = typeof params.reqId === 'string' ? params.reqId : ''
    const newResumeTokenHash = typeof params.newResumeTokenHash === 'string' ? params.newResumeTokenHash : ''
    if (reqId.length === 0 || newResumeTokenHash !== resumeTokenHash) {
      sendPlainOrEncrypted(conn, JSON.stringify({ id: message.id, ok: false, error: { code: 'conflict' } }))
      return
    }
    const installed = {
      v: 1,
      reqId,
      authorizationMode: 'relay-basis',
      currentVersion: 1,
      resumeExpiresAt
    }
    committedInstalls.set(reqId, installed)
    result = installed
  } else if (message.method === 'ping') {
    result = 'pong'
  } else {
    sendPlainOrEncrypted(conn, JSON.stringify({ id: message.id, ok: false, error: { code: 'method_not_found' } }))
    return
  }
  sendPlainOrEncrypted(conn, JSON.stringify({ id: message.id, ok: true, result }))
  log(`rpc ${message.method} id=${message.id} replied`)
}

function handleEncryptedPayload(conn: Conn, payload: string): void {
  if (conn.session === null) {
    return
  }
  if (!conn.authenticated) {
    const opened = conn.session.openText(payload)
    if (opened === null) {
      log('failed to decrypt auth frame')
      conn.ws.close(4003, 'auth decrypt failed')
      return
    }
    const auth = JSON.parse(opened) as {
      type?: string
      v?: number
      transcriptHashB64?: string
      deviceToken?: string
      clientCapabilities?: unknown
    }
    if (
      auth.type !== 'e2ee_auth' ||
      auth.v !== 2 ||
      auth.transcriptHashB64 !== conn.session.transcriptHashB64 ||
      auth.deviceToken !== deviceToken
    ) {
      log(`auth rejected: ${opened}`)
      conn.ws.close(4003, 'auth rejected')
      return
    }
    conn.authenticated = true
    log(`e2ee authenticated transcript=${auth.transcriptHashB64} capabilities=${JSON.stringify(auth.clientCapabilities)}`)
    const reply = conn.session.sealText(
      JSON.stringify({ type: 'e2ee_authenticated', v: 2, transcriptHashB64: conn.session.transcriptHashB64 })
    )
    conn.ws.send(reply)
    return
  }
  const plaintext = conn.session.openText(payload)
  if (plaintext === null) {
    log('failed to decrypt rpc frame')
    fracAndClose(conn)
    return
  }
  handleRpc(conn, plaintext)
}

function fracAndClose(conn: Conn): void {
  conn.ws.close(4003, 'rpc decrypt failed')
}

function handleOpen(conn: Conn, earlyHelloHeader: string | undefined): void {
  const helloJson = (header: string): unknown => {
    try {
      return JSON.parse(Buffer.from(header, 'base64url').toString('utf8'))
    } catch {
      return null
    }
  }
  const earlyHello = earlyHelloHeader ? helloJson(earlyHelloHeader) : null
  if (earlyHelloHeader && earlyHello === null) {
    log('early hello header is not valid base64url JSON')
  }
  if (conn.credential === directorToken) {
    log('director resolving invite: sending relay-moved')
    sendJson(conn.ws, {
      type: 'relay-moved',
      v: 1,
      cellUrl: directorMovedCell,
      assignmentEpoch: directorAssignmentEpoch
    })
    return
  }
  const isInvite = conn.credential === inviteToken
  const isResume = conn.credential === resumeToken
  if (!isInvite && !isResume) {
    log(`rejecting unknown credential: ${conn.credential ?? '<none>'}`)
    sendJson(conn.ws, { type: 'relay-hello', ok: false, code: 4401 })
    setTimeout(() => conn.ws.close(4401, 'invalid invite'), 30)
    return
  }
  const relayHello: Record<string, unknown> = {
    type: 'relay-hello',
    ok: true,
    credentialKind: isInvite ? 'invite' : 'resume',
    leaseExpiresAt: leaseExpiresAt(),
    e2eeHelloForwarded: conn.e2eeHelloForwarded
  }
  if (isResume) {
    relayHello.acceptedCredentialVersion = 1
    relayHello.acceptedAs = 'current'
    relayHello.resumeExpiresAt = resumeExpiresAt
  }
  sendJson(conn.ws, relayHello)
  log(`relay-hello sent kind=${isInvite ? 'invite' : 'resume'} forwarded=${conn.e2eeHelloForwarded}`)
  if (conn.e2eeHelloForwarded && earlyHello !== null) {
    createSession(conn, earlyHello)
    return
  }
  if (conn.session === null) {
    // The client will send e2ee_hello as plaintext after relay-hello when not forwarded.
    log('awaiting client e2ee_hello')
  }
}

function createSession(conn: Conn, hello: unknown): void {
  const session = DesktopMobileE2EEV2Session.create({
    hello,
    serverSecretKey: secretKey,
    expectedContext: { transport: 'relay', relayHostId }
  })
  if (session === null) {
    log('host rejected e2ee_hello')
    conn.ws.close(4002, 'invalid e2ee hello')
    return
  }
  conn.session = session
  conn.ws.send(JSON.stringify(session.ready))
  log(`session created transcript=${session.transcriptHashB64}; sent e2ee_ready`)
}

const wss = new WebSocketServer({ port })
log(`listening on ws://127.0.0.1:${port}`)
log(`relayHostId=${relayHostId} desktopPublicKeyB64=${desktopPublicKeyB64}`)
log(`invite=${inviteToken} director=${directorToken} resumeHashMatches=${resumeTokenHash}`)

wss.on('connection', (ws: WebSocket, req) => {
  const url = new URL(req.url ?? '/', `http://127.0.0.1:${port}`)
  const match = /^\/v1\/connect\/([^/]+)$/.exec(url.pathname)
  if (!match) {
    log(`bad path ${url.pathname}`)
    ws.close(4004, 'bad path')
    return
  }
  const pathRelayHostId = decodeURIComponent(match[1])
  const authorization = req.headers['authorization']
  const e2eeHelloHeader = req.headers['x-orca-e2ee-hello']
  const authText = Array.isArray(authorization) ? authorization[0] : authorization
  const helloText = Array.isArray(e2eeHelloHeader) ? e2eeHelloHeader[0] : e2eeHelloHeader
  log(
    `upgrade path=${url.pathname} relayHostIdMatch=${pathRelayHostId === relayHostId} ` +
      `authorization=${authText ?? '<none>'} helloHeaderLen=${helloText?.length ?? 0} ` +
      `helloHeaderHasPadding=${(helloText ?? '').includes('=')}`
  )
  const conn: Conn = {
    ws,
    credential: null,
    e2eeHelloForwarded: typeof helloText === 'string' && helloText.length > 0,
    session: null,
    authenticated: false,
    closed: false
  }
  if (pathRelayHostId !== relayHostId) {
    ws.close(4409, 'wrong cell')
    return
  }
  ws.on('message', (data: RawData, isBinary: boolean) => {
    if (conn.closed) {
      return
    }
    const text = Array.isArray(data)
      ? Buffer.concat(data).toString('utf8')
      : Buffer.from(data as ArrayBuffer).toString('utf8')
    if (!conn.credential) {
      const frame = JSON.parse(text) as { type?: string; v?: number; mode?: string; credential?: string }
      if (frame.type !== 'relay-auth' || frame.v !== 1 || frame.mode !== 'connect' || typeof frame.credential !== 'string') {
        log(`invalid relay-auth frame: ${text}`)
        ws.close(4401, 'invalid relay-auth')
        return
      }
      conn.credential = frame.credential
      log(`relay-auth credential=${frame.credential}`)
      handleOpen(conn, typeof helloText === 'string' ? helloText : undefined)
      return
    }
    if (isBinary) {
      log('unexpected binary frame in relay sim')
      return
    }
    if (conn.session === null) {
      // Non-forwarded mode: plaintext e2ee_hello arrives after relay-hello.
      try {
        const hello = JSON.parse(text) as unknown
        createSession(conn, hello)
      } catch {
        log('invalid plaintext hello')
        ws.close(4002, 'invalid e2ee hello')
      }
      return
    }
    handleEncryptedPayload(conn, text)
  })
  ws.on('close', (code, reason) => {
    conn.closed = true
    log(`closed code=${code} reason=${reason.toString()}`)
  })
  ws.on('error', (error) => {
    log(`socket error: ${error.message}`)
  })
})
