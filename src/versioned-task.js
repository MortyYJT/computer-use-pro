import { ActionGate } from './action-gate.js'
import { compareScenes, resolveTarget, semanticPlan, snapshot } from './scene.js'

const randomUUID = () => globalThis.crypto.randomUUID()

function required(text) {
  if (typeof text !== 'string' || !text.trim()) throw TypeError('Expected nonempty text')
  return text
}

// Keep the original goal of an unverified action, without a usable point,
// native element reference, or the previous contents of the input field.
function pendingRecord(source) {
  const { intentVersion, sceneVersion, delivery, target } = source
  const plan = semanticPlan(source.plan)
  if (!plan || !target || !['pending', 'sent', 'unknown'].includes(delivery) ||
      ![intentVersion, sceneVersion].every(n => Number.isSafeInteger(n) && n > 0))
    throw TypeError('Invalid pending action')
  return Object.freeze({
    taskId: required(source.taskId), runId: required(source.runId),
    actionId: required(source.actionId), requestId: required(source.requestId),
    intentVersion, sceneVersion, delivery, effect: 'pending', plan,
    target: Object.freeze({ appId: required(target.appId), windowId: required(target.windowId),
      contextId: required(target.contextId), id: required(target.id) }),
  })
}

// All decisions run on the local event loop. Only the acknowledgement of send
// may be asynchronous. Requests, pause handles and bindings stay on the host.
export class VersionedTask {
  #gate = new ActionGate()
  #readScene
  #authorize
  #send
  #release
  #taskId
  #runId = randomUUID()
  #intent
  #intentVersion
  #intentSequence = 0
  #scene = null
  #sceneVersion = 0
  #request = null
  #plan = null
  #ticket = null
  #binding = null
  #pause = null
  #unverified = null
  #actions = new Map()

  constructor({ intent, readScene, authorize, send, checkpoint }, release) {
    if (![readScene, authorize, send].every(fn => typeof fn === 'function'))
      throw TypeError('Expected readScene, authorize and send')
    this.#readScene = readScene
    this.#authorize = authorize
    this.#send = send
    this.#release = release
    this.#taskId = checkpoint ? required(checkpoint.taskId) : randomUUID()
    this.#intent = required(checkpoint ? checkpoint.intent : intent)
    this.#intentVersion = checkpoint ? checkpoint.intentVersion : 1
    if (!Number.isSafeInteger(this.#intentVersion) || this.#intentVersion < 1)
      throw TypeError('Invalid intent version')
    if (checkpoint) {
      if (checkpoint.pending !== null) {
        const record = pendingRecord(checkpoint.pending)
        if (record.taskId !== this.#taskId || record.intentVersion > this.#intentVersion)
          throw TypeError('Invalid pending action')
        this.#unverified = record.actionId
        this.#actions.set(record.actionId, record)
      }
      this.pause('recovery')
    }
  }

  get versions() {
    return { taskId: this.#taskId, runId: this.#runId,
      intentVersion: this.#intentVersion, sceneVersion: this.#sceneVersion }
  }

  get plan() { return this.#plan }
  get suspension() { return this.#pause }
  get pendingAction() { return this.#actions.get(this.#unverified) ?? null }
  get state() {
    const state = this.#gate.state
    return state === 'ready' && this.#unverified ? 'verifying' : state
  }

  // In-memory recovery boundary. Never carry a model request, location or
  // dispatch ticket into the next run.
  checkpoint() {
    if (this.state === 'stopped') throw Error('Closed tasks cannot resume')
    return { taskId: this.#taskId, intent: this.#intent,
      intentVersion: this.#intentVersion, pending: this.pendingAction }
  }

  #invalidate(keepMeaning = false) {
    this.#gate.invalidate()
    this.#ticket = null
    this.#binding = null
    if (!keepMeaning) {
      this.#request = null
      this.#plan = null
    }
  }

  // Sequence is assigned when the instruction arrives, before async processing.
  // The caller supplies the complete, confirmed goal including restrictions.
  revise(intent, sequence = this.#intentSequence + 1) {
    if (this.state === 'stopped' || !Number.isSafeInteger(sequence) ||
        sequence <= this.#intentSequence) return false
    required(intent)
    this.#intentSequence = sequence
    if (intent === this.#intent) return false
    this.#intent = intent
    this.#intentVersion++
    this.#invalidate()
    return true
  }

  // Also called for intermediate changes, including A -> B -> A. Comparing
  // just the two endpoints would miss a temporary switch to another document.
  observe() {
    if (this.state === 'stopped') return 'stopped'
    let next
    try {
      next = snapshot(this.#readScene())
    } catch (error) {
      if (this.#scene) this.#sceneVersion++
      this.#scene = null
      this.#invalidate()
      throw error
    }
    if (!next && !this.#scene) return 'unavailable'
    const change = compareScenes(this.#scene, next)
    if (change !== 'same') {
      this.#scene = next
      this.#sceneVersion++
      this.#invalidate(change === 'moved')
    }
    return next ? change : 'unavailable'
  }

  pause(reason = 'pause') {
    this.#gate.pause()
    if (this.#gate.state !== 'paused') return null
    // A drag may only move the window. Preserve meaning for a fresh check
    // after the user explicitly continues, never the old send capability.
    this.#invalidate(reason === 'takeover')
    this.#pause = Object.freeze({ runId: this.#runId, pauseId: randomUUID(), reason })
    return this.#pause
  }

  // Called by the host after all pause reasons are cleared. Use the handle
  // captured when the user clicked Continue, not the latest handle at return.
  resume(suspension) {
    if (!suspension || suspension !== this.#pause || this.#unverified) return false
    this.observe()
    if (suspension !== this.#pause || !this.#scene || !this.#gate.resume()) return false
    this.#pause = null
    return true
  }

  beginPlan() {
    if (this.state !== 'ready') return null
    this.observe()
    if (!this.#scene || this.state !== 'ready') return null
    this.#invalidate()
    this.#ticket = this.#gate.prepare()
    this.#request = Object.freeze({ ...this.versions, requestId: randomUUID(), intent: this.#intent })
    return this.#request
  }

  expire(request) {
    if (!request || request !== this.#request || this.#plan) return false
    this.#invalidate()
    return true
  }

  acceptPlan(request, proposal) {
    if (!request || request !== this.#request || this.#plan) return false
    const plan = semanticPlan(proposal)
    this.observe()
    if (request !== this.#request || this.#plan) return false
    if (!plan || !resolveTarget(this.#scene, plan)) {
      this.#invalidate()
      return false
    }
    this.#plan = plan
    return true
  }

  locate() {
    if (!this.#plan || this.state !== 'ready') return null
    this.observe()
    if (!this.#plan || this.state !== 'ready') return null
    const target = resolveTarget(this.#scene, this.#plan)
    if (!target || (this.#plan.kind !== 'click' && target.value === this.#plan.value)) {
      this.#invalidate()
      return null
    }
    // Only a new, verified local binding can replace a lost location.
    this.#ticket ??= this.#gate.prepare()
    this.#binding = Object.freeze({ ...this.versions, requestId: this.#request.requestId,
      plan: this.#plan, target })
    return this.#binding
  }

  // Retry local lookup once only if the final check saw movement BEFORE
  // dispatch. A reported failure, a timeout or a pause never retries a send.
  async executePlan(request) {
    if (!request || request !== this.#request || !this.#plan) return 'stale'
    if (this.state !== 'ready') return this.state
    for (let attempt = 0; attempt < 2; attempt++) {
      const binding = this.locate()
      if (!binding) return 'unresolved'
      const result = await this.dispatch(binding)
      if (result !== 'stale' || request !== this.#request ||
          this.state !== 'ready' || this.#sceneVersion === binding.sceneVersion)
        return result
    }
    return 'moving'
  }

  async dispatch(binding) {
    if (!binding || binding !== this.#binding) return 'stale'
    let allowed
    try {
      allowed = this.#authorize(this.#intent, binding)
    } catch (error) {
      this.#invalidate()
      throw error
    }
    if (allowed !== true) {
      this.#invalidate()
      return 'denied'
    }
    this.observe()
    if (binding !== this.#binding || this.state !== 'ready' ||
        binding.intentVersion !== this.#intentVersion || binding.sceneVersion !== this.#sceneVersion ||
        binding.requestId !== this.#request?.requestId) return 'stale'
    const action = Object.freeze({ ...binding, actionId: randomUUID() })
    const ref = pendingRecord({ ...action, delivery: 'pending' })
    const { actionId } = action
    try {
      const result = await this.#gate.dispatch(this.#ticket, () => {
        this.#invalidate()
        this.#unverified = actionId
        this.#actions.set(actionId, ref)
        return this.#send(action)
      })
      if (result === 'sent') this.acknowledge(ref)
      return result
    } catch (error) {
      const record = this.action(ref)
      if (record?.delivery === 'pending')
        this.#actions.set(actionId, Object.freeze({ ...record, delivery: 'unknown' }))
      throw error
    }
  }

  action(ref) {
    const record = this.#actions.get(ref?.actionId)
    return record && record.taskId === ref.taskId && record.runId === ref.runId ? record : null
  }

  acknowledge(ref) {
    const record = this.action(ref)
    if (!record || record.delivery === 'sent') return false
    this.#actions.set(record.actionId, Object.freeze({ ...record, delivery: 'sent' }))
    return true
  }

  // Only the local verifier may report a conclusive result. A timeout or
  // an acknowledgement alone must never unblock another write.
  recordEffect(ref, effect, observedRunId = ref?.runId) {
    const record = this.action(ref)
    if (!record || observedRunId !== this.#runId || record.actionId !== this.#unverified ||
        !['applied', 'not-applied'].includes(effect))
      return false
    const { plan, target, ...history } = record
    this.#actions.set(record.actionId, Object.freeze({ ...history, effect }))
    this.#unverified = null
    if (this.state === 'stopped') this.#release()
    return true
  }

  close() {
    this.#gate.stop()
    this.#invalidate()
    this.#pause = null
    if (!this.#unverified) this.#release()
  }
}
