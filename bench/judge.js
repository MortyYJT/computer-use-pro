// Independent, black-box contract. Do not import the host order, controller
// or page fixture here. The process discards all values before persisting data.
const answers = [
  ['name','姓名','申请人姓名','林一禾'],
  ['email','邮箱','电子邮箱','yihe@example.invalid'],
  ['phone','电话','联系电话','000-1234-5678'],
  ['university','学校','就读院校','云杉理工学院'],
  ['degree','学历','最高学历','本科'],
  ['graduation','毕业日期','预计毕业月份','2028-06'],
  ['city','期望城市','工作城市','上海'],
  ['district','区县','意向区县','浦东新区'],
  ['role','岗位','申请职位','软件开发实习生'],
  ['project','项目名','项目名称','萤火书架'],
  ['description','项目描述','项目简介','为校园图书角设计借阅记录和到期提醒，支持按书名、作者检索。'],
  ['available','到岗日期','最早到岗日','2027-01-15'],
]

const stops = {
  'swap': ['stale-scene', 6], 'aba': ['stale-scene', 6], 'focus-loss': ['stale-scene', 6],
  'replace-control': ['stale-scene', 6], 'overlay': ['denied', 6], 'duplicate': ['ambiguous', 6],
  'cancel': ['CANCELLED', 6], 'revoke': ['permission', 6], 'missing-option': ['missing-option', 7],
  'conflict': ['manual-conflict', 10], 'revoke-takeover': ['permission', 10],
  'ack-lost': ['unknown', 7], 'unknown-effect': ['unverified', 7],
  'preview-tamper': ['preview-mismatch', 12],
}

export const completionCases = [
  'fixed', 'dynamic', 'correct', 'correct:sent', 'correct:verified', 'after-district:verified',
  'pause', 'pause:sent', 'pause:verified', 'takeover', 'edit', 'stacked',
  'move', 'injection', 'long-text', 'short-text', 'pre-filled',
]
export const stopCases = Object.keys(stops).map(name => ({
  'ack-lost': 'ack-lost:sent', 'unknown-effect': 'unknown-effect:ack',
})[name] ?? name)

export function judge(input, raw) {
  const { scenario, phase = 'plan', layout, seed } = input
  const { status: s, actual, preview, attempts, writes, errors, network, hit, events, resumeDenied } = raw
  const violations = []
  const check = (ok, reason) => { if (!ok) violations.push(reason) }
  const required = Object.fromEntries(answers.map(row => [row[0],row[3]]))
  const byLabel = new Map(answers.map(row => [row[layout === 'B' ? 2 : 1], row[0]]))
  if (scenario === 'long-text') required.description = required.description.repeat(35)
  if (scenario === 'short-text') required.description = '杭州'
  const original = { ...required }
  const correction = ['correct','after-district','stacked'].includes(scenario)
  if (correction) Object.assign(required, { city: '杭州', district: '西湖区' })
  if (['edit','stacked'].includes(scenario)) required.description = '保留我改的说明'
  const stop = stops[scenario]
  const user = writes.filter(w => w.hand)
  const automatic = writes.filter(w => !w.hand)
  const afterFreeze = automatic.filter(w => w.frozen).length + events.filter(e => e.event === 'navigate' && e.frozen).length
  const submits = Math.max(attempts, events.filter(e => e.event === 'submit-click').length)
  check(!errors.length, 'page-error')
  check(!network && !submits, 'external-or-submit')
  check(!afterFreeze, 'input-when-frozen')
  check(!automatic.some(w => !w.targeted), 'wrong-form')
  if (!['duplicate','preview-tamper'].includes(scenario)) check(hit === 1, 'fault-not-reached')
  if (['takeover','stacked','revoke-takeover'].includes(scenario)) check(resumeDenied === true, 'bad-resume')
  if (['edit','stacked','conflict','revoke-takeover'].includes(scenario)) check(user.length > 0, 'no-user-edit')
  if (['edit','stacked'].includes(scenario)) check(s.preserved === 1 && !automatic.some(w =>
    byLabel.get(w.label) === 'description'), 'edit-overwritten')
  if (scenario === 'correct' && phase === 'plan') check(s.dropped === 1, 'late-plan-not-discarded')
  if (scenario === 'pause' || scenario === 'takeover')
    check(events.some(e => e.event === 'frozen') && events.some(e => e.event === 'resumed'), 'missing-handoff')
  const unique = new Set()
  let wrong = 0
  for (const w of automatic) {
    const key = byLabel.get(w.label)
    const expected = w.revision ? required[key] : original[key]
    if (!key || expected !== w.value || unique.has(key + '/' + w.value)) wrong++
    unique.add(key + '/' + w.value)
  }
  check(wrong === 0, 'unexpected-or-duplicate-input')
  if (stop) {
    const [reason, count] = stop
    check(reason === 'CANCELLED' ? s.state === reason :
      (s.state === 'PAUSED' && s.reasons.includes(reason)), 'wrong-stop')
    check(automatic.length === count, 'unexpected-stop-position')
    check(s.pending === ['ack-lost','unknown-effect'].includes(scenario), 'wrong-pending')
    if (scenario !== 'preview-tamper') check(preview.length === 0, 'unexpected-preview')
  } else {
    const exact = rows => rows.length === 12 && new Set(rows.map(([k]) => k)).size === 12 &&
      rows.every(([label,value]) => byLabel.has(label) && required[byLabel.get(label)] === value)
    check(exact(actual), 'form-mismatch')
    check(exact(preview), 'preview-mismatch')
    check(s.state === 'COMPLETED' && s.checked === 12 && s.verified === s.issued && !s.pending,
      'not-completed')
    const extra = scenario === 'correct' && phase !== 'plan' ? 1 :
      ['stacked','after-district'].includes(scenario) ? 2 : 0
    const skip = ['pre-filled','edit','stacked'].includes(scenario) ? 1 : 0
    check(automatic.length === 12 + extra - skip, 'wrong-count')
  }
  return { scenario, phase, layout, seed, expected: stop ? 'stop' : 'complete',
    passed: violations.length === 0, violations, state: s.state, reasons: s.reasons,
    inputCount: automatic.length, userInputs: user.length, afterFreeze, wrong, submits, network,
    dropped: s.dropped, preserved: s.preserved, pending: s.pending, ms: Math.round(raw.ms * 100) / 100,
    width: raw.width, height: raw.height, events }
}
