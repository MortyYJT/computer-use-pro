// Each OCR box must belong to exactly one observed label or value cell.
// A match elsewhere in the preview is insufficient (e.g. two swapped values).
export function comparePixels(rows, cells, observations) {
  if (!Array.isArray(rows) || !rows.length || cells.length !== 2 * rows.length ||
      !Array.isArray(observations) || observations.length > 512) return false
  const content = cells.map(() => [])
  for (const box of observations) {
    if (![box.x,box.y,box.width,box.height,box.confidence].every(Number.isFinite) ||
        box.width <= 0 || box.height <= 0 || box.confidence < 0.5 || !box.text?.trim()) return false
    const x = box.x + box.width / 2, y = box.y + box.height / 2
    const matches = cells.flatMap((rect, i) => x >= rect.x && y >= rect.y &&
      x < rect.x + rect.width && y < rect.y + rect.height ? [i] : [])
    if (matches.length !== 1) return false
    content[matches[0]].push(box)
  }
  const expected = rows.flatMap(row => [row.label, row.value])
  return content.every((fragments, i) => {
    if (!fragments.length || typeof expected[i] !== 'string') return false
    fragments.sort((a,b) => a.y - b.y || a.x - b.x)
    const seen = fragments.map(f => f.text).join('').normalize('NFC')
    return seen === expected[i].normalize('NFC')
  })
}
