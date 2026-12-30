// A host grants an explicit, finite set of field names and values. Labels are
// interpreted only inside their page. No page text can extend this order.
function text(value) {
  if (typeof value !== 'string' || !value.trim()) throw Error('invalid-order')
  return value
}

export function compileOrder(source) {
  if (source?.submit !== false || !Array.isArray(source.pages) || !source.pages.length)
    throw Error('invalid-order')
  const keys = new Set()
  const names = new Set([text(source.preview)])
  const pages = source.pages.map(page => {
    if (!page.fields?.length || names.has(text(page.name))) throw Error('invalid-page')
    names.add(page.name)
    const labels = new Set()
    const fields = page.fields.map(field => {
      if (keys.has(text(field.key)) || !field.labels?.length ||
          !['fill', 'select'].includes(field.kind)) throw Error('invalid-field')
      keys.add(field.key)
      for (const label of field.labels) {
        if (labels.has(text(label))) throw Error('overlapping-label')
        labels.add(label)
      }
      return Object.freeze({ key: field.key, kind: field.kind, labels: Object.freeze([...field.labels]),
        value: text(field.value), allowHandEdit: field.allowHandEdit === true })
    })
    return Object.freeze({ name: page.name, next: text(page.next), fields: Object.freeze(fields) })
  })
  return Object.freeze({ submit: false, pages: Object.freeze(pages), preview: source.preview })
}

export function matchFields(page, controls) {
  const inputs = controls.filter(c => c.role !== 'button')
  if (inputs.length !== page.fields.length) return null
  const result = []
  for (const field of page.fields) {
    const matches = inputs.filter(c => field.labels.includes(c.label))
    const expectedRole = field.kind === 'fill' ? 'textbox' : 'combobox'
    if (matches.length !== 1 || matches[0].role !== expectedRole) return null
    result.push({ field, control: matches[0] })
  }
  return result
}

export function verifyPreview(order, rows, values) {
  const expected = order.pages.flatMap(page => page.fields)
  if (!rows || expected.length !== rows.length) return false
  const used = new Set()
  for (const field of expected) {
    const matches = rows.filter(row => field.labels.includes(row.label))
    if (matches.length !== 1 || used.has(matches[0]) || matches[0].value !== values.get(field.key))
      return false
    used.add(matches[0])
  }
  return true
}
