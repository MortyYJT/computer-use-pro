// The policy has the public prompt and the rendered task area. Episode state
// and reward are read only by the outer scorer, after the policy returns.
import { createController } from '../src/index.js'
import { buttonPoint } from '../src/form/hit-point.js'

const instruction = () => document.querySelector('#query')?.innerText
const buttons = area => [...area.querySelectorAll('button')].filter(b =>
  !b.form && b.getClientRects().length && b.checkVisibility({visibilityProperty:true,opacityProperty:true}))
const label = b => b.innerText.trim()

window.cupButtonView = () => ({
  prompt: instruction(), labels: buttons(document.querySelector('#area')).map(label),
})

window.cupButtons = async ({ mode, prompt, labels, steps }) => {
  const area = document.querySelector('#area')
  const log = { issued:0, observed:0, fallback:0, rejected:0, reason:null }
  if (!area || !steps.length || steps.some(s => !s || !labels.includes(s)))
    return { ...log, reason:'unrecognized' }
  const visible = () => buttons(area)
  const current = visible().map(label)
  if (prompt !== instruction() || current.length !== labels.length || current.some((s,i) => s !== labels[i]))
    return { ...log, reason:'stale' }
  const identities = new WeakMap()
  let next = 0, index = 0
  const id = b => {
    if (!identities.has(b)) identities.set(b,String(++next))
    return identities.get(b)
  }
  const point = b => buttonPoint(b.getBoundingClientRect(),
    (x,y) => document.elementFromPoint(x,y) === b, mode === 'interior')
  const available = () => area.isConnected && document.querySelector('#area') === area &&
    prompt === instruction() && !area.querySelector('form')
  function scene() {
    if (!available()) return null
    return { appId:'local-benchmark', windowId:'only', contextId:id(area),
      controls:visible().map(b=>{
        const p = point(b)
        return {id:id(b),label:label(b),role:'button',actionable:!!p && !b.disabled,
          x:p?.x ?? 0,y:p?.y ?? 0}
      }) }
  }
  function valid(b, target) {
    if (!available() || !b || b.disabled || !b.isConnected || id(b)!==target.id ||
        label(b)!==steps[index] || target.label!==steps[index] ||
        visible().filter(e=>label(e)===target.label).length!==1) return false
    const p = point(b)
    return p && p.x===target.x && p.y===target.y
  }
  let receipt
  const task = createController().createVersionedTask({
    intent:'only the requested local button sequence',
    readScene:scene,
    authorize:(_, {target,plan}) => plan.kind==='click' && plan.label===steps[index] &&
      valid(visible().find(b=>id(b)===target.id),target) === true,
    send: async action => {
      const {target} = action
      const btn = visible().find(b=>id(b)===target.id)
      if (!valid(btn,target)) throw Error('changed')
      if (!point(btn).center) log.fallback++
      // Protect the gap between preparing a browser mouse event and the
      // actual event on this isolated page. Never retarget a late click.
      const abort = new AbortController()
      const expected = ['pointerdown','mousedown','pointerup','mouseup','click']
      let cursor = 0
      const guard = e => {
        if (cursor < 0 || e.type!==expected[cursor] || !e.isTrusted || e.target!==btn ||
            e.clientX!==target.x || e.clientY!==target.y || !valid(btn,target)) {
          e.preventDefault()
          e.stopImmediatePropagation()
          cursor = -1
          log.rejected++
          return
        }
        cursor++
      }
      for (const type of expected)
        window.addEventListener(type,guard,{capture:true,signal:abort.signal})
      try {
        log.issued++
        await window.cupLocalClick(target.x,target.y)
        if (cursor!==expected.length) throw Error('unverified')
        log.observed++
        receipt = action
      } finally { abort.abort() }
    },
  })
  try {
    for (;index<steps.length;index++) {
      const matches = visible().filter(b=>label(b)===steps[index])
      if (matches.length!==1) { log.reason='ambiguous'; break }
      if (!point(matches[0])) { log.reason='occluded'; break }
      const request = task.beginPlan()
      if (!request || !task.acceptPlan(request,{kind:'click',label:steps[index]})) {
        log.reason='stale'
        break
      }
      receipt = null
      const sent = await task.executePlan(request)
      if (sent!=='sent' || !receipt || !task.recordEffect(receipt,'applied')) {
        log.reason='unverified'
        break
      }
    }
  } catch { log.reason='unverified' }
  finally { task.close() }
  return log
}
