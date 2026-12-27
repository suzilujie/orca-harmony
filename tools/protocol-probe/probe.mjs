// Minimal legacy (v1) E2EE probe for Orca mobile RPC.
// Usage: node probe.mjs --key <serverPublicKeyB64> [--url ws://127.0.0.1:6768] [--token mock-device-token]
import nacl from 'tweetnacl'

const args = process.argv.slice(2)
const arg = (name, fallback) => {
  const i = args.indexOf(`--${name}`)
  return i >= 0 && args[i + 1] ? args[i + 1] : fallback
}

const url = arg('url', process.env.ORCA_MOBILE_WS_URL ?? 'ws://127.0.0.1:6768')
const token = arg('token', process.env.ORCA_MOBILE_DEVICE_TOKEN ?? 'mock-device-token')
const keyB64 = arg('key', process.env.ORCA_MOBILE_SERVER_KEY ?? '')

if (!keyB64) {
  console.error('Missing --key <serverPublicKeyB64> (printed by mock-server or scanned from pairing QR)')
  process.exit(2)
}

const serverPublicKey = new Uint8Array(Buffer.from(keyB64, 'base64'))
if (serverPublicKey.length !== 32) {
  console.error('Invalid server public key: expected 32 bytes')
  process.exit(2)
}

const clientKeys = nacl.box.keyPair()
const sharedKey = nacl.box.before(serverPublicKey, clientKeys.secretKey)
const encoder = new TextEncoder()
const decoder = new TextDecoder()

const toBase64 = (bytes) => Buffer.from(bytes).toString('base64')
const fromBase64 = (value) => new Uint8Array(Buffer.from(value, 'base64'))

function encrypt(plaintext) {
  const nonce = nacl.randomBytes(nacl.box.nonceLength)
  const box = nacl.box.after(encoder.encode(plaintext), nonce, sharedKey)
  const bundle = new Uint8Array(nonce.length + box.length)
  bundle.set(nonce)
  bundle.set(box, nonce.length)
  return toBase64(bundle)
}

function decrypt(payload) {
  try {
    const bundle = fromBase64(payload)
    if (bundle.length < nacl.box.nonceLength + nacl.box.overheadLength) return null
    const opened = nacl.box.open.after(
      bundle.subarray(nacl.box.nonceLength),
      bundle.subarray(0, nacl.box.nonceLength),
      sharedKey
    )
    return opened ? decoder.decode(opened) : null
  } catch {
    return null
  }
}

const ws = new WebSocket(url)
const listeners = new Set()
let failed = false

function fail(error) {
  if (failed) return
  failed = true
  console.error(`PROBE FAIL: ${error.message}`)
  try {
    ws.close()
  } catch {}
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
      try {
        parsed = predicate(raw)
      } catch {
        parsed = null
      }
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

async function main() {
  await new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('connect timeout')), 5000)
    ws.addEventListener('open', () => {
      clearTimeout(timer)
      resolve()
    })
    ws.addEventListener('error', () => {
      clearTimeout(timer)
      reject(new Error(`connect failed: ${url}`))
    })
  })
  console.log(`connected: ${url}`)

  ws.send(JSON.stringify({ type: 'e2ee_hello', publicKeyB64: toBase64(clientKeys.publicKey) }))
  const ready = await nextMessage((raw) => JSON.parse(raw), 'e2ee_ready')
  if (ready.type !== 'e2ee_ready') throw new Error(`unexpected handshake frame: ${JSON.stringify(ready)}`)
  console.log('handshake: e2ee_ready')

  ws.send(encrypt(JSON.stringify({ type: 'e2ee_auth', deviceToken: token })))
  const auth = await nextMessage(
    (raw) => {
      const plain = decrypt(raw)
      return plain ? JSON.parse(plain) : null
    },
    'e2ee_authenticated'
  )
  if (auth.type !== 'e2ee_authenticated') throw new Error(`auth failed: ${JSON.stringify(auth)}`)
  console.log('auth: e2ee_authenticated')

  let seq = 0
  const pending = new Map()
  listeners.clear()
  ws.addEventListener('message', (event) => {
    const raw = typeof event.data === 'string' ? event.data : Buffer.from(event.data).toString('utf8')
    const plain = decrypt(raw)
    if (!plain) return
    let msg = null
    try {
      msg = JSON.parse(plain)
    } catch {
      return
    }
    const resolve = pending.get(msg.id)
    if (resolve) {
      pending.delete(msg.id)
      resolve(msg)
    }
  })

  const call = (method, params = {}) =>
    new Promise((resolve, reject) => {
      const id = `probe-${++seq}`
      pending.set(id, resolve)
      setTimeout(() => {
        if (pending.delete(id)) reject(new Error(`timeout calling ${method}`))
      }, 8000)
      ws.send(encrypt(JSON.stringify({ id, deviceToken: token, method, params })))
    })

  const worktrees = await call('worktree.ps')
  if (!worktrees.ok) throw new Error(`worktree.ps failed: ${JSON.stringify(worktrees.error)}`)
  const list = worktrees.result?.worktrees ?? []
  console.log(`worktree.ps ok, count=${list.length}`)
  for (const item of list.slice(0, 10)) {
    console.log(`  - ${item.branch ?? '(no branch)'} | ${item.worktreeId} | ${item.path ?? ''}`)
  }

  const repos = await call('repo.list')
  if (repos.ok) {
    const reposList = repos.result?.repos ?? repos.result?.repositories ?? []
    console.log(`repo.list ok, count=${Array.isArray(reposList) ? reposList.length : 'unknown'}`)
    if (Array.isArray(reposList)) {
      for (const repo of reposList.slice(0, 10)) {
        console.log(`  - ${repo.name ?? repo.repoId ?? JSON.stringify(repo).slice(0, 80)}`)
      }
    }
  } else {
    console.log(`repo.list failed: ${JSON.stringify(repos.error)}`)
  }

  await new Promise((r) => setTimeout(r, 100))
  console.log('PROBE OK')
  ws.close()
  process.exit(0)
}

main().catch(fail)
