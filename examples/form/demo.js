import { FormSurface } from '../../src/form/surface.js'
import { FormSession } from '../../src/form/session.js'
import { mountForm } from './fixture.js'
import { application, correction } from './assignment.js'
import { createController } from '../../src/index.js'

const $ = id => document.getElementById(id)
const names = Object.fromEntries(application().pages.flatMap(page => page.fields.map(f => [f.key, f.labels[0]])))
const states = { CREATED: '待开始', CHECKING: '复查中', RUNNING: '填写中', PAUSED: '已暂停',
  COMPLETED: '已核对', CANCELLED: '已终止', FAILED: '未完成' }
const problems = {
  'manual-conflict': '手改值与委托冲突，已停止，未覆盖你的修改。',
  'unexpected-value': '发现计划外的内容，已停止，未覆盖原值。',
  'hit-test': '控件被遮挡或焦点已改变，停止输入。',
  'stale-scene': '等待期间页面已变化，旧操作已丢弃。',
  'unverified': '未能核实刚才的输入，保持暂停，不重复写入。',
  'page-changed': '页面发生意外切换，已停止输入。',
  'preview-mismatch': '预览与当前目标不一致，已停止。',
}

let session, submits, busy, form
const sleep = ms => new Promise(resolve => setTimeout(resolve, ms))
function render() {
  const { state, reasons, revision, checked, preserved, pending } = session.status
  const running = state === 'RUNNING' || state === 'CHECKING'
  const resumable = state === 'PAUSED' && reasons.every(r => ['pause','takeover'].includes(r))
  const blocked = state === 'PAUSED' && !resumable
  const preview = form.querySelector('fieldset:not([hidden]) legend').textContent
  $('pageTitle').textContent = preview === '核对申请' ? '预览 · 未提交' :
    preview === '意向与项目' ? '第 2 页 / 共 2 页' : '第 1 页 / 共 2 页'
  $('state').textContent = states[state]
  $('state').dataset.paused = state === 'PAUSED'
  $('summary').textContent = (revision ? '杭州 · 西湖区' : '上海 · 浦东新区') + '　填到预览页为止'
  $('fill').style.width = checked / 12 * 100 + '%'
  $('count').textContent = '已核对 ' + checked + ' / 12'
  $('edits').textContent = '保留手改 ' + preserved
  $('submits').textContent = '提交尝试 ' + submits
  $('start').disabled = busy || pending || (state !== 'CREATED' && !resumable)
  $('start').textContent = resumable ? '继续任务' : (state === 'CREATED' ? '开始填写' : states[state])
  $('revise').disabled = (!running && !resumable) || Boolean(revision) || preview === '核对申请'
  $('pause').disabled = !running
  $('takeover').disabled = !running
  $('cancel').disabled = !running && state !== 'PAUSED'
  $('hint').textContent = state === 'COMPLETED' ? '12 项均已在预览页逐一核对。CUP 已停手，本页拦截所有提交。' :
    state === 'CANCELLED' ? '已终止。已写入的内容保留，不会自动恢复。' :
    blocked ? (problems[reasons.at(-1)] ?? '缺少可靠的现场证据，已停止。可重新开始演示。') :
    resumable ? '任务保持暂停。可在第二页手改项目描述，点击“继续任务”后将先复查现场。' :
    state === 'FAILED' ? '任务未能完成。可重新开始演示。' :
    '可点“改为杭州”测试城市联动。要体验接管，请在第二页直接编辑项目描述，再点“继续任务”。'
}

function report(e) {
  const action = e.key === 'next' ? '页面切换' : names[e.key]
  const text = { frozen: e.key === 'takeover' ? '已接管，停止后续输入' : '已暂停输入',
    verified: '核对通过 · ' + action, preserved: '已保留手改 · ' + action, checking: '复查当前页面',
    revised: '目标已更新 · 杭州 / 西湖区', discarded: '旧计划失效，未派发',
    ended: e.state === 'COMPLETED' ? '完成预览，未提交' : states[e.state], resumed: '收到继续指令' }[e.type]
  const list = $('events')
  if (text && list.firstElementChild?.lastChild.textContent !== text) {
    const row = document.createElement('li')
    const time = document.createElement('time')
    time.textContent = (e.ms / 1000).toFixed(1) + ' s'
    row.append(time, document.createTextNode(text))
    list.prepend(row)
    if (list.children.length > 5) list.lastChild.remove()
  }
  render()
}

function reset() {
  session?.cancel()
  submits = 0
  busy = false
  $('events').replaceChildren()
  form = mountForm($('sheet'), { onSubmit: () => { submits++; render() } })
  const current = new FormSession({
    surface: new FormSurface(form), order: application(), controller: createController(), delay: 460,
    stage: ({ phase, key }) => phase === 'plan' ? sleep(key === 'description' ? 1500 : 300) : undefined,
    publish: e => { if (session === current) report(e) },
  })
  session = current
  render()
}

$('reset').onclick = reset
$('start').onclick = async () => {
  if (busy || (session.status.state === 'PAUSED' && !session.resume(session.suspension))) return
  busy = true
  const current = session
  await current.run()
  if (current !== session) return
  busy = false
  render()
}
$('pause').onclick = () => session.pause()
$('takeover').onclick = () => session.pause('takeover')
$('cancel').onclick = () => session.cancel()
$('revise').onclick = () => session.revise(correction)
reset()
