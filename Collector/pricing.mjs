// OpenAI Standard text rates in USD per million tokens, checked 2026-12-31.
// https://developers.openai.com/api/docs/pricing/
// Columns: input, output, cached read, 30-minute write, 12-hour write.
// The second row, when present, replaces all rates above 272k input tokens.
const rates = new Map([
  ['gpt-6.3-astra', [[8, 40, 0.4, 10, 20], [16, 60, 0.8, 20, 40]]],
  ['gpt-6.2-astra', [[8, 40, 0.4, 10, 20], [16, 60, 0.8, 20, 40]]],
  ['gpt-6-astra', [[10, 50, 1, 12.5, 25], [20, 75, 2, 25, 50]]],
  ['gpt-6.2-sol', [[2, 10, 0.1, 2.5, 5], [4, 15, 0.2, 5, 10]]],
  ['gpt-6.1-sol', [[2, 10, 0.1, 2.5, 5], [4, 15, 0.2, 5, 10]]],
  ['gpt-6-sol', [[2, 10, 0.2, 2.5, 5], [4, 15, 0.4, 5, 10]]],
  ['gpt-6.1-terra', [[1, 5, 0.05, 1.25, 2.5], [2, 7.5, 0.1, 2.5, 5]]],
  ['gpt-6-luna', [[0.1, 0.5, 0.01, 0.125, 0.25], [0.2, 0.75, 0.02, 0.25, 0.5]]],
  ['gpt-5.6-sol', [[5, 30, 0.5, 6.25, 12.5], [10, 45, 1, 12.5, 25]]],
  ['gpt-5.6-terra', [[2, 12, 0.2, 2.5, 5], [4, 18, 0.4, 5, 10]]],
  ['gpt-5.6-luna', [[0.2, 1.2, 0.02, 0.25, 0.5], [0.4, 1.8, 0.04, 0.5, 1]]],
  ['gpt-5.5', [[5, 30, 0.5], [10, 45, 1]]],
  ['gpt-5.5-pro', [[30, 180], [60, 270]]],
  ['gpt-5.4', [[2.5, 15, 0.25], [5, 22.5, 0.5]]],
  ['gpt-5.4-pro', [[30, 180], [60, 270]]],
  ['gpt-5.4-mini', [[0.75, 4.5, 0.075]]],
  ['gpt-5.4-nano', [[0.2, 1.25, 0.02]]],
  ['gpt-5.3-codex', [[1.75, 14, 0.175]]],
  ['gpt-5.2', [[1.75, 14, 0.175]]],
  ['gpt-5.2-pro', [[21, 168]]],
  ['gpt-5.1', [[1.25, 10, 0.125]]],
  ['gpt-4.1', [[2, 8, 0.5]]],
  ['gpt-4.1-mini', [[0.4, 1.6, 0.1]]],
  ['gpt-4o', [[2.5, 10, 1.25]]],
  ['gpt-4o-mini', [[0.15, 0.6, 0.075]]]
])

// Each request already passed the collector's usage validation and deduplication.
export function estimateCost(requests) {
  let total = 0
  for (const {model, ttl, usage} of requests) {
    // Some gateways add a general availability suffix to the model ID.
    const table = rates.get(model?.endsWith('-ga') ? model.slice(0, -3) : model)
    const {input, output, cached} = usage
    const writes = usage.writes ?? 0
    if (!table || input == null || cached == null || cached + writes > input) return null
    const [standard, long] = table
    const [freshRate, outputRate, readRate, shortWrite, longWrite] =
      long && input > 272000 ? long : standard
    // Codex often omits the TTL. Use the API's 30-minute default in that case.
    if (writes && ttl != null && ttl !== '30m' && ttl !== '12h') return null
    const writeRate = ttl === '12h' ? longWrite : shortWrite
    if ((cached && readRate == null) || (writes && writeRate == null)) return null
    // Reads and writes are subsets of input. Output already includes reasoning.
    total += (input - cached - writes) * freshRate + cached * (readRate ?? 0)
      + writes * (writeRate ?? 0) + output * outputRate
  }
  return total / 1_000_000
}
