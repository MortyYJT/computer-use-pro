// One gate per task. Keep the ticket on the host, never in the model prompt.
// A ticket represents one view of the page and expires on pause or dispatch.
export class ActionGate {
  #state = 'ready'
  #inFlight = false
  #ticket = Symbol()

  get state() {
    return this.#state === 'ready' && this.#inFlight ? 'busy' : this.#state
  }

  // Call BEFORE asking the model. Preparing after the response would allow stale plans.
  prepare() {
    return this.state === 'ready' ? this.#ticket : null
  }

  // A moved target invalidates a binding even when nobody paused the task.
  invalidate() {
    this.#ticket = Symbol()
  }

  pause() {
    if (this.#state !== 'ready') return
    this.invalidate()
    this.#state = 'paused'
  }

  // The caller must first reconcile the target and any manual edits.
  resume() {
    if (this.#state !== 'paused' || this.#inFlight) return false
    this.#state = 'ready'
    return true
  }

  stop() {
    this.#state = 'stopped'
  }

  // send must issue the action synchronously and return its acknowledgement.
  // Async preparation belongs before dispatch. A sent action is not a verified edit.
  async dispatch(ticket, send) {
    if (this.state !== 'ready') return this.state
    if (ticket !== this.#ticket) return 'stale'

    // No await between the final check, consuming the ticket and issuing the action.
    this.invalidate()
    this.#inFlight = true
    try {
      await send()
      return 'sent'
    } catch (error) {
      if (this.#state !== 'stopped') this.#state = 'unknown'
      throw error
    } finally {
      this.#inFlight = false
    }
  }
}
