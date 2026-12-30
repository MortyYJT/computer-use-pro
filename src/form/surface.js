// Adapter for a cooperating, local HTML form only. Each attachment is limited
// to the original form node. Never query another tab or use document-wide ids.
export class FormSurface {
  #root
  #ids = new WeakMap()
  #counter = 0
  #window = crypto.randomUUID()
  #allowed = true
  #lost = false
  #observer
  #controller = new AbortController()
  #epoch = 0

  constructor(form) {
    if (!(form instanceof HTMLFormElement) || !form.isConnected) throw Error('form-unavailable')
    this.#root = form
    this.#observer = new MutationObserver(records => this.#mutations(records))
    this.#observer.observe(form.ownerDocument, { childList: true, subtree: true,
      attributes: true, attributeFilter: ['hidden'] })
  }

  #mutations(records) {
    for (const { target, removedNodes, type } of records) {
      if (type === 'attributes' && target.matches('fieldset') && this.#root.contains(target))
        this.#epoch++
      for (const node of removedNodes) {
        if (node === this.#root || node.contains(this.#root)) this.#lost = true
        if (this.#root.contains(target) && node.nodeType === 1 &&
            (node.matches('input,textarea,select,fieldset,button') ||
            node.querySelector('input,textarea,select,fieldset,button'))) this.#epoch++
      }
    }
  }

  #id(element) {
    if (!element) return null
    if (!this.#ids.has(element)) this.#ids.set(element, 'node-' + ++this.#counter)
    return this.#ids.get(element)
  }

  #page() {
    this.#mutations(this.#observer.takeRecords())
    if (!this.#allowed || this.#lost || !this.#root.isConnected) return null
    const pages = [...this.#root.querySelectorAll('fieldset:not([hidden])')].filter(visible)
    return pages.length === 1 ? pages[0] : null
  }

  #elements(page) {
    return [...page.querySelectorAll('input,textarea,select,button')]
      .filter(el => el.form === this.#root && visible(el))
  }

  #describe(el) {
    const { left, top, width, height } = el.getBoundingClientRect()
    const role = el.tagName === 'BUTTON' ? 'button' : el.tagName === 'SELECT' ? 'combobox' : 'textbox'
    const label = role === 'button' ? el.textContent.trim() :
      el.getAttribute('aria-label')?.trim() || el.labels?.[0]?.innerText.trim()
    const allowed = el.tagName === 'TEXTAREA' || ['text','email','tel','select-one','button'].includes(el.type)
    const actionable = allowed && !el.matches(':disabled,[aria-disabled="true"],[readonly]') && !el.closest('[inert]')
    const value = !allowed || role === 'button' ? null :
      role === 'combobox' ? (el.value ? el.selectedOptions[0].label : '') : el.value
    return { id: this.#id(el), label, role, value, actionable, x: left + width / 2, y: top + height / 2,
      ...(role === 'combobox' && { options: choices(el).map(o => o.label) }) }
  }

  read() {
    const page = this.#page()
    if (!page) return null
    const active = page.ownerDocument.activeElement
    const focus = page.contains(active) ? active : null
    const name = page.querySelector('legend')?.innerText.trim()
    if (!name) return null
    return {
      appId: 'local-form', windowId: this.#window,
      contextId: [this.#id(page), name, this.#epoch].join('/'), name,
      focusId: this.#id(focus),
      selectionId: focus?.selectionStart != null
        ? [focus.selectionStart, focus.selectionEnd, focus.selectionDirection].join('/') : null,
      controls: this.#elements(page).map(el => this.#describe(el)),
    }
  }

  // A scroll can change the layout. Focus before issuing the planning ticket.
  prepare(id, permit) {
    const el = this.#find(id)
    if (!el || !permit()) return false
    el.scrollIntoView({ block: 'nearest', inline: 'nearest', behavior: 'instant' })
    if (!permit() || !this.#hit(el)) return false
    el.focus({ preventScroll: true })
    return permit() && this.#find(id) === el && el === el.ownerDocument.activeElement && this.#hit(el)
  }

  #find(id) {
    const page = this.#page()
    return page && this.#elements(page).find(el => this.#id(el) === id)
  }

  #hit(el) {
    const { x, y } = this.#describe(el)
    const hit = el.ownerDocument.elementFromPoint(x, y)
    return hit === el || (hit && el.contains(hit)) || false
  }

  canIssue(id) {
    const el = this.#find(id)
    return Boolean(el && el === el.ownerDocument.activeElement && this.#hit(el))
  }

  // The only form writer. Do not await, defer, or look up a replacement by
  // label between the final identity/value check and this single operation.
  issue({ target, plan }, permit) {
    const el = this.#find(target.id)
    if (!el || !permit() || el !== el.ownerDocument.activeElement || !this.#hit(el))
      throw Error('target-lost')
    const actual = this.#describe(el)
    if (!actual.actionable || actual.value !== target.value || actual.label !== target.label ||
        actual.role !== target.role || actual.x !== target.x || actual.y !== target.y ||
        this.read()?.contextId !== target.contextId) throw Error('target-changed')
    if (plan.kind === 'click' && el.tagName === 'BUTTON' && el.type === 'button') {
      el.click()
      return
    }
    if (plan.kind === 'select' && actual.role === 'combobox') {
      const options = choices(el).filter(o => o.label === plan.value)
      if (options.length !== 1) throw Error('invalid-option')
      el.selectedIndex = options[0].index
    } else if (plan.kind === 'fill' && actual.role === 'textbox') {
      el.value = plan.value
    } else throw Error('unsupported-control')
    el.dispatchEvent(new Event('input', { bubbles: true }))
    if (permit() && el.isConnected && el.ownerDocument.activeElement === el)
      el.dispatchEvent(new Event('change', { bubbles: true }))
  }

  preview() {
    const page = this.#page()
    if (!page) return null
    const rows = [...page.querySelectorAll('dt')].filter(visible)
    return rows.map(dt => ({ label: dt.innerText.trim(),
      value: dt.nextElementSibling?.matches('dd') && visible(dt.nextElementSibling)
        ? dt.nextElementSibling.textContent : null }))
  }

  watch(takeover, edit) {
    const options = { capture: true, signal: this.#controller.signal }
    for (const type of ['pointerdown', 'keydown', 'beforeinput', 'input']) {
      this.#root.addEventListener(type, event => {
        if (!event.isTrusted) return
        takeover()
        if (type === 'input') edit(this.#id(event.target))
      }, options)
    }
  }

  revoke() { this.#allowed = false }

  close() {
    this.revoke()
    this.#observer.disconnect()
    this.#controller.abort()
  }
}

function choices(el) {
  return [...el.options].filter(o => o.value && !o.matches(':disabled') && !o.hidden)
}

function visible(el) {
  return el.getClientRects().length > 0 && el.checkVisibility({ opacityProperty: true, visibilityProperty: true })
}
