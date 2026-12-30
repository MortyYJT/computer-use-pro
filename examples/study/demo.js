import { FormSession } from '../../src/form/session.js'
import { FormSurface } from '../../src/form/surface.js'
import { createController } from '../../src/index.js'
import { studyForm, studyOrder, labels } from './form.js'
import { example } from './sample.js'

const $ = key => document.getElementById(key)
const sleep = ms => new Promise(resolve => setTimeout(resolve, ms))
let session, form, busy, begun, submits, startTime
const ready = () => $('transcript').checked && $('cv').checked
const headline = {
  CREATED:'待确认', CHECKING:'复查中', RUNNING:'填写中', PAUSED:'已暂停',
  FAILED:'未完成', COMPLETED:'已完成', CANCELLED:'已终止',
}

function render() {
  const status = session.status
  const { state, reasons, checked, pending, revision, preserved } = status
  const active = ['RUNNING','CHECKING'].includes(state)
  const resume = state === 'PAUSED' && reasons.every(r => r === 'pause' || r === 'takeover')
  const preview = state === 'COMPLETED'
  const blocked = state === 'PAUSED' && !resume
  const incomplete = !begun && !ready() && state === 'CREATED'
  const page = form.querySelector('fieldset:not([hidden]) legend').textContent
  const done = page === '核对申请'
  for (const i of [0,1,2]) $('s'+i).classList.toggle('current', i <= (preview ? 2 : begun ? 1 : 0))
  $('pageTitle').textContent = done ? '核对预览 · 未提交' :
    page === '申请意向' ? '第 1 页 / 共 2 页' : '第 2 页 / 共 2 页'
  $('state').textContent = incomplete ? '缺材料' : headline[state]
  $('state').dataset.paused = state === 'PAUSED' || incomplete
  $('owner').textContent = active || resume || blocked ? 'Computer Use Pro' : '申请助手'
  $('sheet').inert = !begun || done || (!active && !resume)
  $('summary').textContent = !ready() ? '个人清单中还有未勾选的材料。' :
    revision ? '语言成绩改为 IELTS 7.5，仍然只填到预览。' : '仅填写这份申请的 12 项资料，不上传、不提交。'
  $('fill').style.width = (checked / 12 * 100) + '%'
  $('count').textContent = '已核对 ' + checked + ' / 12'
  $('edits').textContent = '保留手改 ' + preserved
  $('submits').textContent = '提交尝试 ' + submits
  $('start').hidden = begun && !resume
  $('start').textContent = resume ? '继续任务' : '确认并填写'
  $('start').disabled = busy || pending || incomplete || (state !== 'CREATED' && !resume)
  $('revise').hidden = !begun || done || (!active && !resume)
  $('revise').disabled = Boolean(revision)
  $('pause').hidden = !begun || done || resume
  $('pause').disabled = !active
  $('cancel').hidden = preview || state === 'CANCELLED'
  $('cancel').textContent = begun ? '终止任务' : '暂不填写'
  $('cancel').style.gridColumn = $('pause').hidden ? '1/-1' : ''
  $('transcript').disabled = $('cv').disabled = begun || state !== 'CREATED'
  $('hint').textContent = incomplete ? '材料不齐，未启动填写。请先检查并补齐个人自查清单。' :
    preview ? '已逐项检查预览，申请状态没有改动。现在可以核对右侧的最终内容。' :
    blocked ? '发现冲突或无法确认写入结果，已停手。请检查页面后重置演示。' :
    resume ? '后续输入已暂停。改完项目简介后，点击“继续任务”复查并接着填。' :
    state === 'CANCELLED' ? '没有继续填写。当前页面保留已输入的内容。' :
    state === 'FAILED' ? '任务遇到异常，已停止输入。请重置演示。' :
    active ? '可以随时暂停。在第二页点击项目简介可直接接管，停止输入不会自动恢复。' :
    '已选择申请档案和示例项目「萤火书架」。清单仅代表个人自查，请自行核对学校正式要求。'
  $('tip').hidden = preview
  $('tip').textContent = blocked || state === 'CANCELLED' ? '所有输入都只发生在这张本地模拟表单里。' :
    !begun ? '试试看　先取消勾选一项材料，再勾回并确认，观察填写何时被允许启动。' :
    page === '申请意向' ? '试试看　点击“把语言成绩改为 IELTS 7.5”，这个改变会带到下一页。' :
    '试试看　把项目简介换成自己的一句话，再点“继续任务”。其他字段与已确认资料冲突时会停下。'
  $('result').hidden = !preview
  $('result').textContent = '已核对 12 项资料。' + (revision ? '已按要求更新语言成绩。' : '') +
    (preserved ? '保留了你手改的项目简介。' : '') + '申请未提交。'
}

function line(message) {
  const list = $('events')
  if (list.firstElementChild?.lastChild.textContent === message) return
  const li = document.createElement('li')
  const time = document.createElement('time')
  time.textContent = ((performance.now()-startTime)/1000).toFixed(1) + ' s'
  li.append(time, document.createTextNode(message))
  list.prepend(li)
  if (list.children.length > 4) list.lastChild.remove()
}

function log(e) {
  const message = {
    frozen: e.key === 'takeover' ? '手动接管，冻结输入' : '暂停后续输入',
    verified: e.key === 'next' ? '检查页面切换' : '写入并复核 · ' + labels[e.key],
    preserved: '保留手动修改 · ' + labels[e.key], resumed:'点击继续，复查现场',
    revised: '更新要求，旧计划失效', discarded:'丢弃过期计划', ended:headline[e.state],
  }[e.type]
  if (message) line(message)
  render()
}

function reset() {
  session?.cancel()
  submits = 0
  busy = begun = false
  startTime = performance.now()
  $('events').replaceChildren()
  $('transcript').checked = $('cv').checked = true
  form = studyForm($('sheet'), { onSubmit: () => { submits++; render() } }).form
  const current = new FormSession({ surface: new FormSurface(form), order: studyOrder(example),
    controller: createController(), delay: 330,
    stage: ({ phase, key }) => phase === 'plan' ? sleep(key === 'description' ? 2300 : 200) : undefined,
    publish: e => { if (current === session) log(e) },
  })
  session = current
  line('已载入虚构申请，等待确认')
  render()
}

$('reset').onclick = reset
$('transcript').onchange = $('cv').onchange = render
$('start').onclick = async () => {
  if (busy || !ready() || (begun && !session.resume(session.suspension))) return
  if (!begun) line('用户确认，已交给 CUP')
  begun = busy = true
  const current = session
  await current.run()
  if (current !== session) return
  busy = false
  render()
}
$('pause').onclick = () => session.pause()
$('cancel').onclick = () => session.cancel()
$('revise').onclick = () => session.revise({ english: 'IELTS 7.5' })
reset()
