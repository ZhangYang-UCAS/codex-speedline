import { spawn } from 'node:child_process'
import { readFileSync } from 'node:fs'
import { createInterface } from 'node:readline'
import { closeDatabases, query, sample } from './session.mjs'

const parent = process.ppid
const once = process.argv.includes('--once')
let visible = !process.argv.includes('--hidden')
let previous
let pinned = false
let active
let remote
let retryAt = 0
let retries = 0

function setting(key) {
  const row = query('.codex-global-state', 'SELECT value FROM settings WHERE key=?', key)
  return row && JSON.parse(row.value)
}

function selectedThread() {
  if (once && process.env.CODEX_THREAD_ID) return {host: 'local', id: process.env.CODEX_THREAD_ID}
  const saved = setting('desktop-last-route-v1')
  const route = typeof saved === 'string' ? saved : saved?.route
  if (!route?.startsWith('/')) return null
  const url = new URL(route, 'file:///')
  const [, scope, raw] = url.pathname.split('/')
  if (scope !== 'local' || !raw) return null
  // Desktop uses /local/<thread>?hostId=... for SSH chats as well.
  let host = url.searchParams.get('hostId') || saved?.hostId
  let id = decodeURIComponent(raw)
  if (id.startsWith('client-new-thread:')) {
    const key = id
    id = setting('client-thread-bindings-v1')?.[key]
    if (!id) {
      const prefix = 'thread-client-id-v1:'
      const reverse = query('.codex-global-state',
        "SELECT key FROM settings WHERE key LIKE 'thread-client-id-v1:%' AND value=?", JSON.stringify(key))
      if (!reverse) return null
      const binding = decodeURIComponent(reverse.key.slice(prefix.length))
      const split = binding.lastIndexOf(':')
      if (split < 1 || (host && host !== binding.slice(0, split))) return null
      host = binding.slice(0, split)
      id = binding.slice(split + 1)
    }
  }
  if (!id || typeof id !== 'string') return null
  if (!host && !query('state_5', 'SELECT 1 FROM threads WHERE id=?', id)) {
    host = setting('thread-project-membership-host-ids')?.[id]
    if (!host) {
      const activity = setting('thread-user-activity-times-v1')
      const hosts = new Set()
      for (const key of Object.keys(activity ?? {})) {
        try {
          const pair = JSON.parse(key)
          if (Array.isArray(pair) && pair[1] === id) hosts.add(pair[0])
        } catch { /* Older keys can be plain thread IDs. */ }
      }
      if (hosts.size === 1) host = hosts.values().next().value
    }
  }
  return {host: host || 'local', id}
}

function sameThread(a, b) {
  return a?.host === b?.host && a?.id === b?.id
}

function publish(message) {
  const json = JSON.stringify({...message, pinned})
  if (previous !== json) process.stdout.write(json + '\n')
  previous = json
}

function stopRemote() {
  if (!remote) return
  const {child, timeout} = remote
  remote = undefined
  clearTimeout(timeout)
  child.kill()
}

// Feed the same reader to Node over stdin. No remote installation or file copy.
// Only the trusted OpenSSH alias goes into argv, the thread ID stays in JSON.
function remoteSource(id) {
  const source = file => readFileSync(new URL(file, import.meta.url), 'utf8')
  let reader = source('./session.mjs')
  for (const file of ['./response-metrics.mjs', './pricing.mjs']) {
    const encoded = Buffer.from(source(file)).toString('base64')
    reader = reader.replace("'" + file + "'", "'data:text/javascript;base64," + encoded + "'")
  }
  return reader + '\nconst target = ' + JSON.stringify({id, once}) + '\n' + source('./remote.mjs')
}

function startRemote({host, id}) {
  const connections = setting('codex-managed-remote-connections')
  const connection = connections?.find(entry => entry.hostId === host)
  const alias = connection?.alias
  // Only accept a single OpenSSH config alias registered by Codex.
  if (typeof alias !== 'string' || !/^[a-zA-Z0-9_][a-zA-Z0-9_.-]{0,252}$/.test(alias)) {
    publish({state: 'sshUnknown'})
    retryAt = Date.now() + 5000
    return
  }
  const source = remoteSource(id)
  const child = spawn('/usr/bin/ssh', [
    '-T', '-o', 'BatchMode=yes', '-o', 'ConnectTimeout=8', '-o', 'StrictHostKeyChecking=yes',
    '-o', 'ClearAllForwardings=yes', '-o', 'ForwardAgent=no', '-o', 'ServerAliveInterval=5',
    '-o', 'ServerAliveCountMax=2', '--', alias,
    'cd "$HOME/.codex" && exec env NODE_DISABLE_COMPILE_CACHE=1 node --no-warnings --input-type=module -'
  ], {stdio: ['pipe', 'pipe', 'ignore']})
  const stream = {child, message: {state: 'connecting'}}
  remote = stream
  if (!once) publish(stream.message)
  function failed() {
    if (remote !== stream) return
    stopRemote()
    // A fresh foreground transition or thread change also permits a new attempt.
    retryAt = retries++ === 0 ? Date.now() + 15000 : Infinity
    publish({state: Number.isFinite(retryAt) ? 'sshUnavailable' : 'sshDisconnected'})
    if (once) process.exitCode = 1
  }
  stream.timeout = setTimeout(failed, 20000)
  child.once('error', failed)
  child.once('close', failed)
  child.stdin.on('error', failed)
  const lines = createInterface({input: child.stdout})
  lines.on('line', line => {
    if (remote !== stream || !line.startsWith('hud:')) return
    try {
      const message = JSON.parse(line.slice(4))
      if (!pinned && !sameThread(active, selectedThread())) return
      stream.timeout.refresh()
      retries = 0
      message.name = 'SSH · ' + alias
      stream.message = message
      publish(message)
      if (once) stopRemote()
    } catch { failed() }
  })
  child.stdin.end(source)
}

function tick() {
  if (process.ppid !== parent) return shutdown()
  if (!visible) return
  try {
    const next = pinned ? active : selectedThread()
    if (!sameThread(active, next)) {
      stopRemote()
      active = next
      retryAt = 0
      retries = 0
      previous = undefined
    }
    if (active && active.host !== 'local') {
      if (remote) publish(remote.message)
      else if (Date.now() >= retryAt) startRemote(active)
      return
    }
    const message = sample(active?.id)
    if (pinned || sameThread(active, selectedThread())) publish(message)
  } catch {
    stopRemote()
    closeDatabases()
    publish({state: 'unavailable'})
  }
}

function shutdown() {
  stopRemote()
  process.exit(0)
}

if (!once) {
  const commands = createInterface({input: process.stdin})
  commands.on('line', command => {
    if (command === 'pin') pinned = !!active
    if (command === 'follow') pinned = false
    if (command === 'hide') {
      visible = false
      stopRemote()
    }
    if (command === 'refresh') {
      visible = true
      retryAt = 0
      retries = 0
      previous = undefined
    }
    tick()
  })
  commands.on('close', shutdown)
  process.on('SIGTERM', shutdown)
  setInterval(tick, 250)
}
tick()
