// E2EE v2 probe for Orca mobile RPC (independent implementation of the v2 wire spec).
// Usage: node probe-v2.mjs --key <serverPublicKeyB64> [--url ws://127.0.0.1:6769] [--token mock-device-token]
import nacl from 'tweetnacl'
import { createHash, hkdfSync } from 'node:crypto'

const args = process.argv.slice(2)
const arg = (name, fallback) => {
  const i = args.indexOf(`--${name}`)
  return i >= 0 && args[i + 1] ? args[i + 1] : fallback
}

const url = arg('url', process.env.ORCA_MOBILE_WS_URL ?? 'ws://127.0.0.1:6769')
const token = arg('token', process.env.ORCA_MOBILE_DEVICE_TOKEN ?? 'mock-device-token')
const keyB64 = arg('key', process.env.ORCA_MOBILE_SERVER_KEY ?? '')

if (!keyB64) {
  console.error('Missing --key <serverPublicKeyB64>')
  process.exit(2)
}

const serverPublicKey = new Uint8Array(Buffer.from(keyB64, 'base64'))
if (serverPublicKey.length !== 32) {
  console.error('Invalid server public key: expected 32 bytes')
  process.exit(2)
}

const enc = new TextEncoder()
const dec = new TextDecoder()
const toB64 = (bytes) => Buffer.from(bytes).toString('base64')
const fromB64 = (value) => new Uint8Array(Buffer.from(value, 'base64'))
const concat = (...parts) => {
  const total = parts.reduce((n, part) => n + part.length, 0)
  const out = new Uint8Array(total)
  let offset = 0
  for (const part of parts) {
    out.set(part, offset)
    offset += part.length
  }
  return out
}
const u32 = (value) => {
  const bytes = new Uint8Array(4)
  new DataView(bytes.buffer).setUint32(0, value, false)
  return bytes
}
const listNums = (values) => concat(u32(values.length), ...values.map(u32))
const listStrs = (values) =>
  concat(u32(values.length), ...values.map((v) => {
    const bytes = enc.encode(v)
    return concat(u32(bytes.length), bytes)
  }))
const equalBytes = (a, b) => a.length === b.length && a.every((v, i) => v === b[i])

// --- handshake -------------------------------------------------------------
const clientKeys = nacl.box.keyPair()
const clientNonce = nacl.randomBytes(32)
const hello = {
  type: 'e2ee_hello',
  v: 2,
  clientPublicKeyB64: toB64(clientKeys.publicKey),
  clientNonceB64: toB64(clientNonce),
  capabilities: { framing: [2], payloadKinds: ['text', 'binary'] },
  context: { protocol: 'orca-mobile-e2ee', initiator: 'mobile', responder: 'desktop', transport: 'direct' }
}

const ws = new WebSocket(url)
const listeners = new Set()
let failed = false

function fail(error) {
  if (failed) return
  failed = true
  console.error(`PROBE-V2 FAIL: ${error.message}`)
  try { ws.close() } catch {}
  process.exit(1)
}

function nextMessage(predicate, label, timeoutMs = 8000) {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      listeners.delete(listener)
      reject(new Error(`timeout waiting for ${label}`))
    }, timeoutMs)
    const listener = (raw) => {
      let parsed = null
      try { parsed = predicate(raw) } catch { parsed = null }
      if (parsed) {
        clearTimeout(timer)
        listeners.delete(listener)
        resolve(parsed)
      }
    }
    listeners.add(listener)
  })
}

ws.addEventListener('message', (event) => {
  const raw = typeof event.data === 'string' ? event.data : Buffer.from(event.data).toString('utf8')
  for (const listener of [...listeners]) listener(raw)
})
ws.addEventListener('error', () => fail(new Error(`WebSocket error on ${url}`)))

function encodeTranscript(helloMsg, readyMsg, clientPublicKey, desktopPublicKey, clientNonceBytes, desktopNonceBytes) {
  const ctx = (prefix, context) => [
    [`${prefix}.context.protocol`, enc.encode(context.protocol)],
    [`${prefix}.context.initiator`, enc.encode(context.initiator)],
    [`${prefix}.context.responder`, enc.encode(context.responder)],
    [`${prefix}.context.transport`, enc.encode(context.transport)],
    [`${prefix}.context.relay-host-id`, enc.encode(context.relayHostId ?? '')]
  ]
  const fields = [
    ['domain', enc.encode('orca-mobile-e2ee/v2/transcript')],
    ['mobile-to-desktop.type', enc.encode(helloMsg.type)],
    ['mobile-to-desktop.version', u32(helloMsg.v)],
    ['mobile-to-desktop.client-public-key', clientPublicKey],
    ['mobile-to-desktop.client-nonce', clientNonceBytes],
    ['mobile-to-desktop.capabilities.framing', listNums(helloMsg.capabilities.framing)],
    ['mobile-to-desktop.capabilities.payload-kinds', listStrs(helloMsg.capabilities.payloadKinds)],
    ...ctx('mobile-to-desktop', helloMsg.context),
    ['desktop-to-mobile.type', enc.encode(readyMsg.type)],
    ['desktop-to-mobile.version', u32(readyMsg.v)],
    ['desktop-to-mobile.desktop-public-key', desktopPublicKey],
    ['desktop-to-mobile.client-nonce-echo', clientNonceBytes],
    ['desktop-to-mobile.desktop-nonce', desktopNonceBytes],
    ['desktop-to-mobile.selection.framing', u32(readyMsg.selection.framing)],
    ['desktop-to-mobile.selection.payload-kinds', listStrs(readyMsg.selection.payloadKinds)],
    ...ctx('desktop-to-mobile', readyMsg.context)
  ]
  return concat(...fields.map(([name, value]) => {
    const nameBytes = enc.encode(name)
    return concat(u32(nameBytes.length), nameBytes, u32(value.length), value)
  }))
}

// --- v2 frames -------------------------------------------------------------
const FRAME_VERSION = 2
const HEADER_LENGTH = 42
const NONCE_LENGTH = 24
const dirByte = (d) => (d === 'mobile-to-desktop' ? 0 : 1)
const kindByte = (k) => (k === 'text' ? 0 : 1)

function buildHeader(sessionId, direction, payloadKind, counter) {
  const header = new Uint8Array(HEADER_LENGTH)
  header.set(sessionId, 0)
  header[32] = dirByte(direction)
  header[33] = kindByte(payloadKind)
  new DataView(header.buffer).setBigUint64(34, counter, false)
  return header
}

function buildNonce(sessionId, direction, payloadKind, counter) {
  const nonce = new Uint8Array(NONCE_LENGTH)
  nonce.set(sessionId.subarray(0, 12), 0)
  nonce[12] = FRAME_VERSION
  nonce[13] = dirByte(direction)
  nonce[14] = kindByte(payloadKind)
  nonce[15] = 0
  new DataView(nonce.buffer).setBigUint64(16, counter, false)
  return nonce
}

function sealFrame(schedule, direction, payloadKind, counter, payloadBytes) {
  const key = direction === 'mobile-to-desktop' ? schedule.mobileToDesktopKey : schedule.desktopToMobileKey
  const header = buildHeader(schedule.sessionId, direction, payloadKind, counter)
  const plaintext = concat(header, payloadBytes)
  const nonce = buildNonce(schedule.sessionId, direction, payloadKind, counter)
  const box = nacl.secretbox(plaintext, nonce, key)
  return concat(nonce, box)
}

function openFrame(schedule, direction, payloadKind, expectedCounter, frame) {
  if (frame.length < NONCE_LENGTH + 16 + HEADER_LENGTH) return null
  const key = direction === 'mobile-to-desktop' ? schedule.mobileToDesktopKey : schedule.desktopToMobileKey
  const nonce = buildNonce(schedule.sessionId, direction, payloadKind, expectedCounter)
  if (!equalBytes(frame.subarray(0, NONCE_LENGTH), nonce)) return null
  const opened = nacl.secretbox.open(frame.subarray(NONCE_LENGTH), nonce, key)
  if (!opened) return null
  const header = buildHeader(schedule.sessionId, direction, payloadKind, expectedCounter)
  if (!equalBytes(opened.subarray(0, HEADER_LENGTH), header)) return null
  return opened.subarray(HEADER_LENGTH)
}

async function main() {
  await new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('connect timeout')), 5000)
    ws.addEventListener('open', () => { clearTimeout(timer); resolve() })
    ws.addEventListener('error', () => { clearTimeout(timer); reject(new Error(`connect failed: ${url}`)) })
  })
  console.log(`connected: ${url}`)

  ws.send(JSON.stringify(hello))
  const ready = await nextMessage((raw) => JSON.parse(raw), 'e2ee_ready (v2)')
  if (ready.type !== 'e2ee_ready' || ready.v !== 2) throw new Error(`unexpected ready: ${JSON.stringify(ready).slice(0, 200)}`)
  if (ready.clientNonceB64 !== hello.clientNonceB64) throw new Error('client nonce mismatch')
  const desktopPublicKey = fromB64(ready.desktopPublicKeyB64)
  if (!equalBytes(desktopPublicKey, serverPublicKey)) throw new Error('desktop public key does not match pinned key')
  if (!ready.selection || ready.selection.framing !== 2) throw new Error('unexpected framing selection')
  if (ready.selection.cipher && ready.selection.cipher !== 'xsalsa20-poly1305') throw new Error(`unsupported cipher: ${ready.selection.cipher}`)
  if (JSON.stringify(ready.context) !== JSON.stringify(hello.context)) throw new Error('context mismatch')
  console.log('handshake: e2ee_ready (v2)')

  const desktopNonce = fromB64(ready.desktopNonceB64)
  const transcript = encodeTranscript(hello, ready, clientKeys.publicKey, desktopPublicKey, clientNonce, desktopNonce)
  const transcriptHash = new Uint8Array(createHash('sha256').update(transcript).digest())
  const transcriptHashB64 = toB64(transcriptHash)
  const sharedSecret = nacl.box.before(desktopPublicKey, clientKeys.secretKey)
  const salt = new Uint8Array(createHash('sha256').update(concat(enc.encode('orca-mobile-e2ee/v2/salt\0'), clientNonce, desktopNonce)).digest())
  const info = concat(enc.encode('orca-mobile-e2ee/v2/session\0'), transcriptHash)
  const expanded = new Uint8Array(hkdfSync('sha256', sharedSecret, salt, info, 96))
  const schedule = {
    transcriptHash,
    transcriptHashB64,
    mobileToDesktopKey: expanded.slice(0, 32),
    desktopToMobileKey: expanded.slice(32, 64),
    sessionId: expanded.slice(64, 96)
  }

  let outCounter = 0n
  let inCounter = 0n
  const sendSealedText = (obj) => {
    const bytes = sealFrame(schedule, 'mobile-to-desktop', 'text', outCounter, enc.encode(JSON.stringify(obj)))
    outCounter += 1n
    ws.send(toB64(bytes))
  }

  // listeners for sealed replies
  const pending = new Map()
  const sealedListeners = new Set()
  ws.addEventListener('message', (event) => {
    if (typeof event.data !== 'string') return
    let frameBytes
    try { frameBytes = fromB64(event.data) } catch { return }
    const opened = openFrame(schedule, 'desktop-to-mobile', 'text', inCounter, frameBytes)
    if (!opened) return
    inCounter += 1n
    let msg
    try { msg = JSON.parse(dec.decode(opened)) } catch { return }
    for (const l of [...sealedListeners]) l(msg)
    const resolve = pending.get(msg.id)
    if (resolve) { pending.delete(msg.id); resolve(msg) }
  })

  const authReply = await new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('timeout waiting for e2ee_authenticated')), 8000)
    sealedListeners.add((msg) => {
      clearTimeout(timer)
      resolve(msg)
    })
    sendSealedText({ type: 'e2ee_auth', v: 2, transcriptHashB64, deviceToken: token })
  })
  if (authReply.type !== 'e2ee_authenticated' || authReply.v !== 2 || authReply.transcriptHashB64 !== transcriptHashB64) {
    throw new Error(`auth failed: ${JSON.stringify(authReply).slice(0, 200)}`)
  }
  console.log('auth: e2ee_authenticated (v2)')

  let seq = 0
  const call = (method, params = {}) =>
    new Promise((resolve, reject) => {
      const id = `probe2-${++seq}`
      pending.set(id, resolve)
      setTimeout(() => { if (pending.delete(id)) reject(new Error(`timeout calling ${method}`)) }, 8000)
      sendSealedText({ id, deviceToken: token, method, params })
    })

  const worktrees = await call('worktree.ps')
  if (!worktrees.ok) throw new Error(`worktree.ps failed: ${JSON.stringify(worktrees.error)}`)
  const wt = worktrees.result?.worktrees ?? []
  console.log(`worktree.ps ok, count=${wt.length}`)
  for (const item of wt.slice(0, 10)) console.log(`  - ${item.branch ?? '(no branch)'} | ${item.worktreeId} | ${item.path ?? ''}`)

  const repos = await call('repo.list')
  if (repos.ok) {
    const repoList = repos.result?.repos ?? repos.result?.repositories ?? []
    console.log(`repo.list ok, count=${Array.isArray(repoList) ? repoList.length : 'unknown'}`)
    if (Array.isArray(repoList)) for (const repo of repoList.slice(0, 10)) console.log(`  - ${repo.name ?? repo.displayName ?? repo.id ?? JSON.stringify(repo).slice(0, 80)}`)
  } else {
    console.log(`repo.list failed: ${JSON.stringify(repos.error)}`)
  }

  await new Promise((r) => setTimeout(r, 100))
  console.log('PROBE-V2 OK')
  ws.close()
  process.exit(0)
}

main().catch(fail)
