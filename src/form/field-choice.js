import { compileOrder } from './order.js'

// The host, never the model, grants exactly two possible destinations for
// two approved values. Both must still be empty and uniquely identifiable.
export function presentChoice(order, pageIndex, view, options, values) {
  const { body, title, candidates, mode } = options
  const page = order.pages[pageIndex]
  if (!page || page.name !== view?.name || body === title ||
      !['labels','inline','image'].includes(mode) || !Array.isArray(candidates) ||
      candidates.length !== 2 || new Set(candidates).size !== 2 ||
      candidates.some(s => typeof s !== 'string' || !s.trim() || s.length > 60)) return null
  const pair = page.fields.filter(f => f.key === body || f.key === title)
  const others = page.fields.filter(f => f.key !== body && f.key !== title)
  if (pair.length !== 2 || pair.some(f => f.kind !== 'fill') ||
      others.some(f => f.labels.some(l => candidates.includes(l)))) return null
  const slots = view.controls.filter(c => candidates.includes(c.label))
  if (slots.length !== 2 || new Set(slots.map(s => s.label)).size !== 2 ||
      slots.some(s => !s.actionable || s.role !== 'textbox' || s.value !== '')) return null
  if (mode === 'image') {
    if (Math.abs(slots[0].y - slots[1].y) > 2 || slots[0].x === slots[1].x) return null
    slots.sort((a,b) => a.x - b.x)
  }
  const bodyLabel = pair.find(f => f.key === body).labels[0]
  const titleLabel = pair.find(f => f.key === title).labels[0]
  const labels = slots.map(s => s.label)
  const prompt = {
    target: bodyLabel, other: titleLabel,
    ...(mode === 'image' ? { image: true } : { options: labels }),
    ...(mode === 'inline' && { original: values.get(body) }),
  }
  return { prompt, slots }
}

export function bindChoice(order, index, options, slots, answer) {
  if (answer !== 'A' && answer !== 'B') return null
  const selected = answer === 'A' ? 0 : 1
  const page = order.pages[index]
  const assigned = new Map([[options.body, slots[selected]], [options.title, slots[1 - selected]]])
  const fields = page.fields.map(f => assigned.has(f.key) ? { ...f, labels: [assigned.get(f.key).label] } : f)
  const pages = order.pages.with(index, { ...page, fields })
  return { order: compileOrder({ ...order, pages }), assigned }
}
