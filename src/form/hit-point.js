// For authorized plain buttons only, when all interior points have the same
// meaning. Never use a neighboring button or an outside point as a fallback.
const inner = [0.5, 0.15, 0.85]
export function buttonPoint(rect, hit, sampleInterior = false) {
  if (!rect || typeof hit !== 'function') return null
  const { left, top, width, height } = rect
  if (![left,top,width,height].every(Number.isFinite) || width < 1 || height < 1) return null
  const positions = sampleInterior ? inner : [0.5]
  for (const fy of positions) for (const fx of positions) {
    const x = Math.floor(left + width * fx), y = Math.floor(top + height * fy)
    if (x <= left || y <= top || x >= left + width || y >= top + height) continue
    if (hit(x, y) === true) return { x, y, center: fx === 0.5 && fy === 0.5 }
  }
  return null
}
