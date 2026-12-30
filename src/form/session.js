import { createController } from '../index.js'
import { compileOrder, matchFields, verifyPreview } from './order.js'
import { presentChoice, bindChoice } from './field-choice.js'
import { compareScenes, snapshot } from '../scene.js'

const terminal = new Set(['COMPLETED', 'CANCELLED', 'FAILED'])
const wait = ms => new Promise(resolve => setTimeout(resolve, ms))
const defaultController = createController()

// Single-writer loop for local cooperative forms. The user, host and test
// harness may interrupt between awaits. None of their messages can write.
export class FormSession {
  #surface
  #task
  #order
  #values
  #history = new Map()
  #manual = new Set()
  #reasons = new Map()
  #checkpoint = null
  #cursor = 0
  #state = 'CREATED'
  #phase = 'idle'
  #active
  #revision = 0
  #hook
  #publish
  #last
  #started
  #now
  #delay
  #attempts = 0
  #waitingFor
  #expected
  #failure
  #progress = new Set()
  #issued = 0
  #verified = 0
  #dropped = 0
  #manualCount = 0
  #checkPixels
  #choice
  #assigned = new Map()
  #generation = 0
  #decisions = 0
  #sequence = 0
  #stopWaiting

  constructor({ surface, order, controller = defaultController, stage = () => {},
    publish = () => {}, delay = 0, clock = () => performance.now(), checkPixels, fieldChoice }) {
    this.#surface = surface
    this.#order = compileOrder(order)
    this.#values = new Map(this.#order.pages.flatMap(page => page.fields.map(f => [f.key, f.value])))
    this.#hook = stage
    this.#checkPixels = checkPixels
    if (fieldChoice) {
      if (typeof fieldChoice.ask !== 'function' || !Number.isInteger(fieldChoice.page) ||
          !this.#order.pages[fieldChoice.page]) throw Error('invalid-choice')
      this.#choice = { ...fieldChoice, candidates: [...fieldChoice.candidates] }
    }
    this.#publish = publish
    this.#now = clock
    this.#started = clock()
    this.#delay = delay
    this.#task = controller.createVersionedTask({
      intent: 'local form · preview only · revision 0',
      readScene: () => surface.read(),
      authorize: (_, binding) => this.#authorized(binding),
      send: action => {
        surface.issue(action, () => this.#running())
        this.#last = action
        this.#issued++
        this.#event('issued', this.#expected.key)
        return this.#stage('sent', this.#expected.key)
      },
    })
    surface.watch(() => this.pause('takeover'), id => this.#manual.add(id))
  }

  get status() {
    return { state: this.#state, phase: this.#phase, reasons: [...this.#reasons.keys()],
      page: this.#cursor, checked: this.#progress.size, fields: this.#values.size,
      revision: this.#revision, issued: this.#issued, verified: this.#verified, dropped: this.#dropped,
      pending: Boolean(this.#task.pendingAction), preserved: this.#manualCount, failure: this.#failure,
      decisions: this.#decisions }
  }

  // This handle is captured at click time. A subsequent pause replaces it.
  get suspension() { return this.#checkpoint }

  #running() { return this.#state === 'RUNNING' && !this.#reasons.size }
  #event(type, key) {
    this.#publish({ type, key, ms: Math.round((this.#now() - this.#started) * 100) / 100,
      scene: this.#task.versions.sceneVersion, ...this.status })
  }

  #stage(phase, key) {
    this.#phase = phase
    return this.#hook({ phase, key, revision: this.#revision })
  }

  pause(reason = 'pause') {
    if (terminal.has(this.#state)) return null
    const handle = this.#task.pause(reason)
    this.#generation++
    this.#stopWaiting?.()
    this.#state = 'PAUSED'
    this.#checkpoint = Object.freeze({ handle, reason })
    this.#reasons.set(reason, this.#checkpoint)
    this.#event('frozen', reason)
    return this.#checkpoint
  }

  resume(handle, method = 'click') {
    if (this.#state !== 'PAUSED' || !handle || handle !== this.#checkpoint ||
        !['click','voice'].includes(method) || this.#task.pendingAction) return false
    if (![...this.#reasons.keys()].every(r => r === 'pause' || (r === 'takeover' && method === 'click')))
      return false
    this.#state = 'CHECKING'
    if (!this.#task.resume(handle.handle)) {
      this.#state = 'PAUSED'
      return false
    }
    this.#reasons.clear()
    this.#waitingFor = null
    this.#checkpoint = null
    this.#event('resumed')
    return true
  }

  // Only the host can replace an instruction. A revision does not change the
  // page, field permissions or stop-at-preview constraint, or clear a pause.
  revise(patch, sequence = this.#sequence + 1) {
    if (terminal.has(this.#state) || !patch || typeof patch !== 'object' ||
        !Number.isSafeInteger(sequence) || sequence <= this.#sequence) return false
    const changes = Object.entries(patch)
    if (!changes.length || changes.some(([key, value]) => !this.#values.has(key) ||
        typeof value !== 'string' || !value.trim())) return false
    this.#sequence = sequence
    if (changes.every(([key, value]) => this.#values.get(key) === value)) return false
    this.#revision++
    this.#stopWaiting?.()
    this.#task.revise('local form · preview only · revision ' + this.#revision, sequence)
    for (const [key, value] of changes) {
      if (this.#values.get(key) !== value) this.#progress.delete(key)
      this.#values.set(key, value)
    }
    this.#event('revised')
    return true
  }

  revoke() {
    if (terminal.has(this.#state)) return
    this.#surface.revoke()
    this.pause('permission')
  }

  cancel() {
    if (!terminal.has(this.#state)) this.#finish('CANCELLED')
  }

  #finish(state, failure) {
    if (terminal.has(this.#state)) return
    this.#state = state
    this.#stopWaiting?.()
    this.#failure = failure
    this.#checkpoint = null
    this.#task.close()
    this.#surface.close()
    this.#event('ended')
  }

  run() {
    if (!this.#active) {
      this.#active = Promise.resolve().then(async () => {
        let outcome
        do {
          outcome = await this.#loop()
        } while (this.#state === 'CHECKING')
        return outcome
      }).catch(() => {
        this.#finish('FAILED', 'runtime-error')
        return this.status
      }).finally(() => { this.#active = null })
    }
    return this.#active
  }

  #authorized({ plan, target }) {
    const e = this.#expected
    return this.#running() && this.#order.submit === false && e.revision === this.#revision &&
      this.#surface.canIssue(target.id) &&
      target.id === e.id && target.value === e.oldValue && target.contextId === e.context &&
      plan.label === e.label && plan.kind === e.kind &&
      (e.kind === 'click' ? e.label === this.#order.pages[this.#cursor]?.next :
        plan.value === this.#values.get(e.key))
  }

  #choose(view, page) {
    if (!view || view.name !== page.name) return { block: 'page-changed' }
    const matches = matchFields(page, view.controls)
    if (!matches) return { block: 'ambiguous' }
    let next = null
    for (const { field, control } of matches) {
      const { key } = field
      if (this.#assigned.has(key) && this.#assigned.get(key).id !== control.id)
        return { block: 'target-replaced' }
      if (this.#manual.has(control.id)) {
        if (!control.value || (!field.allowHandEdit && control.value !== this.#values.get(key)))
          return { block: 'manual-conflict' }
        if (field.allowHandEdit && control.value !== this.#values.get(key)) {
          this.#values.set(key, control.value)
          this.#manualCount++
          this.#event('preserved', key)
        }
        this.#manual.delete(control.id)
      }
      const desired = this.#values.get(key)
      const previous = this.#history.get(key)
      if (previous && previous.id !== control.id) return { block: 'target-replaced' }
      if (control.value === desired) {
        this.#progress.add(key)
        this.#history.set(key, { id: control.id, value: desired })
        continue
      }
      this.#progress.delete(key)
      // Never overwrite a pre-existing or silently changed non-empty value.
      if (control.value && previous?.value !== control.value) return { block: 'unexpected-value' }
      if (previous && previous.value === desired) return { block: 'value-disappeared' }
      if (next) continue
      if (!control.actionable) return { waiting: key }
      if (field.kind === 'select' && control.options.filter(o => o === desired).length !== 1)
        return { block: 'missing-option' }
      next = { key, control, plan: { kind: field.kind, label: control.label, value: desired } }
    }
    if (next) return next
    const buttons = view.controls.filter(c => c.role === 'button' && c.label === page.next)
    if (buttons.length !== 1 || !buttons[0].actionable) return { block: 'invalid-navigation' }
    return { key: 'next', control: buttons[0], plan: { kind: 'click', label: page.next } }
  }

  #effect(action, key) {
    const after = this.#surface.read()
    const { target, plan } = action
    if (!after || after.windowId !== target.windowId || after.appId !== target.appId) return false
    if (plan.kind === 'click') {
      const next = this.#order.pages[this.#cursor + 1]?.name ?? this.#order.preview
      if (after.name !== next || after.contextId === target.contextId) return false
      this.#cursor++
    } else {
      const control = after.controls.find(c => c.id === target.id)
      if (after.contextId !== target.contextId || control?.label !== target.label ||
          control.role !== target.role || control.value !== plan.value) return false
      this.#history.set(key, { id: target.id, value: plan.value })
      if (plan.value === this.#values.get(key)) this.#progress.add(key)
    }
    return this.#task.recordEffect(action, 'applied')
  }

  async #execute(view, step) {
    const { key, control, plan } = step
    const revision = this.#revision
    const permit = () => this.#running() && this.#revision === revision
    if (!this.#surface.prepare(control.id, permit)) {
      if (permit()) this.pause('hit-test')
      return
    }
    const request = this.#task.beginPlan()
    if (!request) return void this.pause('no-scene')
    this.#expected = { ...plan, key, id: control.id, context: view.contextId,
      oldValue: control.value ?? null, revision }
    this.#event('planned', key)
    await this.#stage('plan', key)
    if (!this.#task.acceptPlan(request, plan)) {
      this.#dropped++
      this.#event('discarded', key)
      if (permit()) this.pause('stale-scene')
      return
    }
    if (!permit()) return
    this.#last = null
    const result = await this.#task.executePlan(request).catch(() => 'unknown')
    if (terminal.has(this.#state)) return
    const action = this.#last
    if (result !== 'sent' || !action) return void this.pause(result)
    await this.#stage('ack', key)
    if (terminal.has(this.#state)) return
    if (!this.#effect(action, key)) return void this.pause('unverified')
    this.#verified++
    this.#last = null
    this.#event('verified', key)
    await this.#stage('verified', key)
  }

  async #resolve(view) {
    const options = this.#choice
    const before = snapshot(view)
    const question = presentChoice(this.#order, this.#cursor, view, options, this.#values)
    if (!before || !question || this.#decisions >= 2) return void this.pause('ambiguous')
    const revision = this.#revision, generation = this.#generation
    this.#phase = 'choosing'
    this.#event('choosing')
    if (!this.#running() || generation !== this.#generation || revision !== this.#revision) return
    this.#decisions++
    let timer, answer
    try {
      const timeout = new Promise(resolve => {
        this.#stopWaiting = () => resolve(null)
        timer = setTimeout(() => resolve(null), options.timeout ?? 30000)
      })
      answer = await Promise.race([options.ask(question.prompt), timeout])
      if (options.crossCheck && (answer === 'A' || answer === 'B') &&
          this.#running() && generation === this.#generation && revision === this.#revision) {
        // A position-biased answer can look perfectly valid. Ask the same
        // model once with the labels exchanged. Disagreement blocks both edits.
        if (!question.prompt.options || this.#decisions >= 2 ||
            compareScenes(before, snapshot(this.#surface.read())) === 'changed')
          return void this.pause('stale-scene')
        this.#decisions++
        const reverse = { ...question.prompt, options: [...question.prompt.options].reverse() }
        const check = await Promise.race([options.ask(reverse), timeout])
        if (check !== (answer === 'A' ? 'B' : 'A')) answer = null
      }
    } catch { answer = null }
    finally { clearTimeout(timer); this.#stopWaiting = null }
    if (!this.#running() || generation !== this.#generation || revision !== this.#revision) {
      this.#dropped++
      this.#event('discarded')
      return
    }
    const movement = compareScenes(before, snapshot(this.#surface.read()))
    if (movement === 'changed' || (options.mode === 'image' && movement !== 'same'))
      return void this.pause('stale-scene')
    const binding = bindChoice(this.#order, this.#cursor, options, question.slots, answer)
    if (!binding) return void this.pause('ambiguous')
    this.#order = binding.order
    this.#assigned = binding.assigned
    this.#choice = null
  }

  async #loop() {
    if (terminal.has(this.#state) || this.#state === 'PAUSED') return this.status
    this.#state = 'CHECKING'
    this.#event('checking')
    if (this.#state !== 'CHECKING') return this.status
    if (!this.#surface.read()) {
      this.pause('no-scene')
      return this.status
    }
    this.#state = 'RUNNING'
    while (this.#running()) {
      const view = this.#surface.read()
      const page = this.#order.pages[this.#cursor]
      if (this.#choice?.page === this.#cursor) {
        await this.#resolve(view)
        continue
      }
      if (!page) {
        const rows = this.#surface.preview()
        if (view?.name !== this.#order.preview || !verifyPreview(this.#order, rows, this.#values)) {
          this.pause('preview-mismatch')
          break
        }
        if (this.#checkPixels) {
          const version = this.#revision
          this.#phase = 'visual-check'
          let timer, ok
          try {
            const timeout = new Promise(resolve => {
              this.#stopWaiting = () => resolve(false)
              timer = setTimeout(() => resolve(false), 15000)
            })
            ok = await Promise.race([this.#checkPixels(rows), timeout])
          } catch { ok = false }
          finally { clearTimeout(timer); this.#stopWaiting = null }
          if (!this.#running()) break
          if (ok !== true || this.#revision !== version ||
              this.#surface.read()?.contextId !== view.contextId ||
              !verifyPreview(this.#order, this.#surface.preview(), this.#values)) {
            this.pause('visual-unconfirmed')
            break
          }
        }
        this.#finish('COMPLETED')
        break
      }
      const step = this.#choose(view, page)
      if (step.block) { this.pause(step.block); break }
      if (step.waiting) {
        this.#waitingFor ??= this.#now()
        if (this.#now() - this.#waitingFor > 2000) { this.pause('load-timeout'); break }
        await wait(10)
        continue
      }
      this.#waitingFor = null
      if (++this.#attempts > this.#values.size * 4 + 12) { this.pause('no-progress'); break }
      await this.#execute(view, step)
      if (this.#delay && this.#running()) await wait(this.#delay)
    }
    return this.status
  }
}
