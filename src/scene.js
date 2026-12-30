// The desktop adapter supplies only the controls relevant to the current step.
// Copy their primitive fields so later mutations cannot rewrite our baseline.
function named(value) {
  return typeof value === 'string' && value.trim().length > 0
}

export function snapshot(view) {
  if (!view) return null
  const { appId, windowId, contextId, focusId = null, selectionId = null, controls } = view
  if (![appId, windowId, contextId].every(named) ||
      (focusId !== null && !named(focusId)) ||
      (selectionId !== null && !named(selectionId)) || !Array.isArray(controls)) return null

  const elements = []
  const points = new Map()
  for (const control of controls) {
    if (!control) return null
    const { id, label, role, value = null, actionable, x, y } = control
    if (![id, label, role].every(named) || points.has(id) ||
        typeof actionable !== 'boolean' || !Number.isFinite(x) || !Number.isFinite(y) ||
        (role === 'textbox' && typeof value !== 'string') ||
        (value !== null && typeof value !== 'string')) return null
    const element = { id, label, role, value, actionable }
    if (role === 'combobox') {
      if (typeof value !== 'string' || !Array.isArray(control.options) ||
          !control.options.every(named)) return null
      element.options = Object.freeze([...control.options])
    }
    elements.push(element)
    points.set(id, { x, y })
  }
  elements.sort((a, b) => a.id < b.id ? -1 : a.id > b.id ? 1 : 0)
  return { identity: { appId, windowId, contextId, focusId, selectionId, elements }, points }
}

export function compareScenes(previous, current) {
  // snapshot builds records in a fixed property order, sorted by control id.
  // Keep this check portable to the browser executing the final dispatch.
  if (!previous || !current ||
      JSON.stringify(previous.identity) !== JSON.stringify(current.identity))
    return 'changed'
  for (const [id, point] of previous.points) {
    const next = current.points.get(id)
    if (!next || next.x !== point.x || next.y !== point.y) return 'moved'
  }
  return 'same'
}

// Model-provided coordinates, element handles and IDs never enter a plan.
export function semanticPlan(proposal) {
  if (!proposal) return null
  const { kind, label, value } = proposal
  if (!named(label)) return null
  if ((kind === 'fill' || kind === 'select') && typeof value === 'string')
    return Object.freeze({ kind, label, value })
  if (kind === 'click') return Object.freeze({ kind, label })
  return null
}

export function resolveTarget(scene, plan) {
  const { appId, windowId, contextId, elements } = scene.identity
  const role = { fill: 'textbox', select: 'combobox', click: 'button' }[plan.kind]
  const matches = elements.filter(e => e.role === role && e.label === plan.label)
  if (matches.length !== 1 || !matches[0].actionable) return null
  const [element] = matches
  if (role === 'combobox' && element.options.filter(value => value === plan.value).length !== 1)
    return null
  return Object.freeze({ appId, windowId, contextId, ...element, ...scene.points.get(element.id) })
}
