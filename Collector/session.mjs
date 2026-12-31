import { DatabaseSync } from 'node:sqlite'
import { closeSync, openSync, readSync, realpathSync, statSync } from 'node:fs'
import { homedir } from 'node:os'
import { join, sep } from 'node:path'
import { analyzeResponseMetrics } from './response-metrics.mjs'
import { estimateCost } from './pricing.mjs'

const home = join(homedir(), '.codex')
const chartLimit = 24
const databases = new Map()
let lastKey
let lastMessage

function database(name) {
  let db = databases.get(name)
  if (!db) {
    db = new DatabaseSync(join(home, name + '.sqlite'), { readOnly: true })
    db.exec('PRAGMA busy_timeout = 200; PRAGMA query_only = ON; PRAGMA temp_store = MEMORY')
    databases.set(name, db)
  }
  return db
}

export function closeDatabases() {
  lastKey = undefined
  for (const db of databases.values()) db.close()
  databases.clear()
}

export function query(name, sql, ...args) {
  return database(name).prepare(sql).get(...args)
}

// Read only complete JSONL records from one indexed turn. Keep the response
// metadata for matching, never keep message bodies in the session cache.
function readTurn(file, start, end) {
  const fd = openSync(file, 'r')
  const buffer = Buffer.allocUnsafe(Math.min(256 * 1024, end - start))
  const records = []
  let pending = []
  try {
    while (start < end) {
      const count = readSync(fd, buffer, 0, Math.min(end - start, buffer.length), start)
      if (!count) throw new Error('Rollout changed during read')
      start += count
      const chunk = buffer.subarray(0, count)
      let from = 0
      for (let newline = chunk.indexOf(10); newline !== -1; newline = chunk.indexOf(10, from)) {
        const line = chunk.subarray(from, newline)
        const full = pending.length ? Buffer.concat([...pending, line]) : line
        pending = []
        from = newline + 1
        if (!full.length) continue
        try {
          const record = JSON.parse(full.toString('utf8'))
          const p = record.payload
          if (record.type === 'response_item') {
            record.payload = {type: p.type, role: p.role, id: p.id, call_id: p.call_id,
              summary: p.summary?.length === 0 ? [] : undefined, content: p.content?.length ? [true] : null}
          } else if (p?.type === 'item_completed' && p.item) {
            const item = p.item
            p.item = {type: item.type, id: item.id, status: item.status,
              summary_text: item.summary_text?.length === 0 ? [] : undefined,
              raw_content: item.raw_content?.length === 0 ? [] : undefined}
          } else if (record.type === 'compacted') {
            record.payload = {}
          } else if (record.type !== 'token_usage_record' && record.type !== 'turn_context' &&
                     !['task_started', 'task_complete', 'turn_aborted', 'token_count', 'context_compacted'].includes(p?.type)) {
            continue
          }
          records.push(record)
        } catch {
          records.push(null)
        }
      }
      if (from < count) pending.push(Buffer.from(chunk.subarray(from)))
    }
  } finally {
    closeSync(fd)
  }
  return records
}

function summarize(id, turn, records, previous) {
  const result = {
    state: turn.status === 'inProgress' ? 'running' : 'finished',
    start: turn.started_at, duration: turn.duration_ms ?? null
  }
  let latest = previous.latest
  let capacity = previous.capacity
  let cumulative = previous.cumulative
  let compacting = previous.compacting
  let totals
  for (const record of records) {
    const p = record?.payload
    if (!p || (p.thread_id && p.thread_id !== id)) continue
    if (p.type === 'task_started' && p.turn_id !== turn.turn_id) return {state: 'waiting'}
    if (p.turn_id && p.turn_id !== turn.turn_id) continue
    if (record.type === 'turn_context') result.model = p.model
    if (record.type === 'compacted' || p.type === 'context_compacted' ||
        (p.type === 'item_completed' && p.item?.type === 'ContextCompaction')) {
      // The previous request no longer represents the compacted context.
      latest = null
      compacting = true
    } else if (record.type === 'token_usage_record') {
      result.model = p.model ?? result.model
      cumulative = p.thread_token_usage ?? cumulative
      totals = p.turn_token_usage ?? totals
      if (p.usage) {
        latest = p.usage
        compacting = false
      }
    } else if (p.type === 'task_started') {
      capacity = p.model_context_window ?? capacity
      result.start = Date.parse(record.timestamp) / 1000 || result.start
    } else if (p.type === 'token_count' && p.info) {
      const info = p.info
      capacity = info.model_context_window ?? capacity
      const next = info.total_token_usage
      const changed = next && next.total_tokens !== cumulative?.total_tokens
      if (info.last_token_usage && (!compacting || changed)) {
        latest = info.last_token_usage
        compacting = false
      }
      cumulative = next ?? cumulative
    } else if (p.type === 'task_complete' || p.type === 'turn_aborted') {
      result.state = p.type === 'turn_aborted' ? 'aborted' : 'finished'
      result.ttft = p.time_to_first_token_ms
      result.duration = p.duration_ms ?? result.duration
    }
  }
  const metrics = analyzeResponseMetrics(records, turn.turn_id, {
    sessionId: id, priorOutput: previous.cumulative?.output_tokens, priorModel: previous.model
  })
  const generation = metrics.generation
  const usage = totals ?? metrics.usage
  result.input = usage?.input_tokens
  result.output = usage?.output_tokens
  result.cached = usage?.cached_input_tokens
  result.writes = usage?.cache_write_input_tokens
  result.reasoning = usage?.reasoning_output_tokens
  result.total = usage?.total_tokens
  // Price settled requests, including compactions and responses without timing.
  // Use the reported totals as a guard against billing partial or mirrored usage.
  const matched = metrics.usageByRequest && metrics.usage.total_tokens === result.total &&
    metrics.usage.input_tokens === result.input && metrics.usage.output_tokens === result.output &&
    metrics.usage.cached_input_tokens === result.cached &&
    (metrics.usage.cache_write_input_tokens ?? 0) === (result.writes ?? 0)
  result.costUSD = matched ? estimateCost(metrics.usageByRequest) : null
  result.toolMs = metrics.toolMs
  result.toolSumMs = metrics.toolSumMs
  result.toolCount = metrics.toolCount
  result.modelAndWaitMs = metrics.modelAndWaitMs
  result.steps = metrics.responses - metrics.scopes.compaction.responses
  result.measured = generation.sampleAvailable ? generation.measuredResponses : 0
  result.measuredOutput = generation.sampleAvailable ? generation.outputTokens : 0
  result.eligibleOutput = metrics.outputTokens - metrics.scopes.compaction.outputTokens
  result.speed = generation.measuredTps
  result.modelMs = generation.sampleAvailable ? generation.durationMs : null
  result.coverage = result.eligibleOutput > 0 ? result.measuredOutput / result.eligibleOutput : null
  // Preserve the original session step before filtering out untimed responses.
  const measured = []
  for (const [index, sample] of metrics.samples.entries()) {
    if (sample.speed == null) continue
    result.peak = Math.max(result.peak ?? 0, sample.speed)
    measured.push({...sample, step: previous.steps + index + 1})
  }
  result.samples = measured.slice(-chartLimit)
  result.recent = result.samples.at(-1)?.speed
  return { ...result, cumulative, latest, capacity, compacting }
}

function emptyHistory() {
  return { steps: 0, measured: 0, measuredOutput: 0, eligibleOutput: 0, decodeMs: 0,
    ttftMs: 0, ttftCount: 0, samples: [], total: 0, input: 0, cached: 0, costUSD: 0 }
}

function includeTurn(history, turn) {
  history.steps += turn.steps
  history.measured += turn.measured
  history.measuredOutput += turn.measuredOutput
  history.eligibleOutput += turn.eligibleOutput
  history.decodeMs += turn.modelMs ?? 0
  if (Number.isFinite(turn.ttft)) {
    history.ttftCount++
    history.ttftMs += turn.ttft
  }
  if (turn.peak != null) history.peak = Math.max(history.peak ?? 0, turn.peak)
  history.recent = turn.recent ?? history.recent
  history.samples = history.samples.concat(turn.samples).slice(-chartLimit)
  history.capacity = turn.capacity
  history.latest = turn.latest
  history.compacting = turn.compacting
  history.cumulative = turn.cumulative
  history.model = turn.model
  history.total += turn.total ?? 0
  if (turn.total && turn.costUSD == null) history.costUSD = null
  else if (history.costUSD != null) history.costUSD += turn.costUSD ?? 0
  history.input += turn.input ?? 0
  if (turn.input && turn.cached == null) history.cached = null
  else if (history.cached != null) history.cached += turn.cached ?? 0
}

// Only immutable turns are cached. Replacing the active turn instead of adding
// its snapshots prevents double counting when usage is mirrored or replayed.
const histories = new Map()
function sessionHistory(file, id, turns, stat) {
  const history = emptyHistory()
  const old = histories.get(id)
  const reuse = old && old.file === file && old.ino === stat.ino && old.size <= stat.size &&
    (old.size < stat.size || old.mtime === stat.mtimeMs)
  const completed = []
  let samePrefix = reuse
  for (let i = 0; i < turns.length - 1; i++) {
    const turn = turns[i]
    const end = turn.rollout_end_byte_offset ?? turns[i + 1].rollout_byte_offset
    const key = [turn.turn_id, turn.rollout_byte_offset, end, turn.status].join('/')
    if (end > stat.size || end < turn.rollout_byte_offset) return null
    if (old?.completed[i]?.key !== key) samePrefix = false
    const summary = samePrefix ? old.completed[i].summary
      : summarize(id, turn, readTurn(file, turn.rollout_byte_offset, end), history)
    if (summary.state === 'waiting') return null
    completed.push({key, summary})
    includeTurn(history, summary)
  }
  histories.delete(id)
  histories.set(id, {file, ino: stat.ino, size: stat.size, mtime: stat.mtimeMs, completed})
  if (histories.size > 6) histories.delete(histories.keys().next().value)
  return history
}

function sessionReading(current, history, thread, round) {
  includeTurn(history, current)
  const { latest, cumulative, capacity, costUSD, ...message } = current
  message.round = round
  message.name = thread.name?.trim().slice(0, 96)
  message.sessionTotal = cumulative?.total_tokens ?? (history.total || thread.tokens_used)
  message.sessionInput = cumulative?.input_tokens ?? history.input
  message.sessionCached = cumulative ? cumulative.cached_input_tokens : history.cached
  message.sessionCostUSD = history.total > 0 && history.total === message.sessionTotal &&
    history.input === message.sessionInput && history.cached === message.sessionCached
    ? history.costUSD : null
  message.sessionSteps = history.steps
  message.sessionMeasured = history.measured
  message.sessionDecodeMs = history.decodeMs
  message.sessionSpeed = history.decodeMs ? 1000 * history.measuredOutput / history.decodeMs : null
  message.sessionCoverage = history.eligibleOutput ? history.measuredOutput / history.eligibleOutput : null
  message.peak = history.peak
  message.recent = history.recent
  message.samples = history.samples
  message.ttftCount = history.ttftCount
  message.averageTTFT = history.ttftCount ? history.ttftMs / history.ttftCount : null
  message.capacity = capacity
  if (latest) {
    message.used = latest.total_tokens
    if (capacity > 0) message.context = Math.min(100, latest.total_tokens * 100 / capacity)
    message.contextRead = latest.cached_input_tokens
    message.contextInput = latest.input_tokens
    message.contextOutput = latest.output_tokens
  }
  return message
}

export function sample(id) {
  if (!id) return {state: 'noLocal'}
  const thread = query('state_5', 'SELECT rollout_path, name, tokens_used FROM threads WHERE id=?', id)
  if (!thread?.rollout_path) return {state: 'waiting'}
  const file = realpathSync(thread.rollout_path)
  if (!file.startsWith(realpathSync(join(home, 'sessions')) + sep)) return {state: 'waiting'}
  const stat = statSync(file)
  const historyDB = database('thread_history_1')
  const version = historyDB.prepare('PRAGMA data_version').get().data_version
  const key = [id, file, thread.name, thread.tokens_used, stat.ino, stat.size, stat.mtimeMs, version].join('/')
  if (key === lastKey) return lastMessage
  const turns = historyDB.prepare(
    `SELECT turn_id, status, started_at, duration_ms, rollout_byte_offset, rollout_end_byte_offset
       FROM thread_turns WHERE thread_id=? ORDER BY rollout_ordinal`).all(id)
  const turn = turns.at(-1)
  if (!turn || turn.rollout_byte_offset > stat.size) return {state: 'waiting'}
  const history = sessionHistory(file, id, turns, stat)
  if (!history) return {state: 'waiting'}
  const current = summarize(id, turn, readTurn(file, turn.rollout_byte_offset, stat.size), history)
  if (current.state === 'waiting') return current
  const message = sessionReading(current, history, thread, turns.length)
  const agents = query('state_5',
    `SELECT count(*) AS agents, sum(t.tokens_used) AS agentTokens
       FROM thread_spawn_edges e LEFT JOIN threads t ON e.child_thread_id=t.id
       WHERE e.parent_thread_id=?`, id)
  if (agents.agents) Object.assign(message, agents)
  lastKey = key
  lastMessage = message
  return message
}
