// One ledger per scenario and configuration. Only aggregate token counters
// enter it; never store a prompt, screenshot, answer or authorization token.
function count(value) { return Number.isSafeInteger(value) && value >= 0 }

export class UsageLedger {
  #tasks = new Map()
  #requests = new Map()
  #ambiguous = false

  start(task) {
    if (!task || this.#tasks.has(task)) throw Error('Expected new task')
    this.#tasks.set(task, { complete: false, passed: false })
  }

  // Call at the physical model boundary. Retried attempts need distinct ids.
  attempt(task, request) {
    if (!this.#tasks.has(task)) throw Error('Unknown task')
    if (!request) { this.#ambiguous = true; return }
    const prior = this.#requests.get(request)
    if (!prior) this.#requests.set(request, { task })
    else if (prior.task !== task) this.#ambiguous = true
  }

  // input/output must already include any vendor-reported cached, image or
  // reasoning components. Late receipts can complete a known pending attempt.
  usage(task, request, receipt) {
    const entry = this.#requests.get(request)
    if (!entry || entry.task !== task) { this.#ambiguous = true; return }
    if (!count(receipt?.input) || !count(receipt?.output)) return
    if (entry.total !== undefined && (entry.input !== receipt.input || entry.output !== receipt.output)) {
      this.#ambiguous = true
      return
    }
    Object.assign(entry, { input: receipt.input, output: receipt.output, total: receipt.input + receipt.output })
  }

  finish(task, { passed, attemptsKnown }) {
    const state = this.#tasks.get(task)
    if (!state || state.ended || typeof passed !== 'boolean') throw Error('Invalid completion')
    Object.assign(state, { ended: true, passed, complete: attemptsKnown === true })
  }

  summary() {
    const tasks = [...this.#tasks.values()]
    const successes = tasks.filter(t => t.passed).length
    const known = [...this.#requests.values()].filter(r => count(r.total))
    const input = known.reduce((s,r) => s + r.input, 0)
    const output = known.reduce((s,r) => s + r.output, 0)
    const accounted = !this.#ambiguous && tasks.length > 0 && tasks.every(t => t.complete)
    const complete = accounted && known.length === this.#requests.size && count(input + output)
    return { tasks: tasks.length, successes, requests: accounted ? this.#requests.size : null,
      observed: this.#requests.size, reported: known.length, input, output, knownTotal: input + output,
      complete, perSuccess: complete && successes ? (input + output) / successes : null }
  }
}
