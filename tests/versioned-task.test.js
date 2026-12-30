import test from 'node:test'
import assert from 'node:assert/strict'
import { createController } from 'computer-use-pro'

const goal = '期望城市填杭州，先别提交'
const fill = Object.freeze({ kind: 'fill', label: '期望城市', value: '杭州' })

function fixture(options = {}) {
  const controller = createController()
  const sent = []
  const field = { id: 'f1', role: 'textbox', label: fill.label,
    value: '', actionable: true, x: 10, y: 20 }
  const view = { appId: 'browser', windowId: 'w', contextId: 'form-a',
    focusId: 'f1', controls: [field] }
  const task = controller.createVersionedTask({
    intent: goal,
    readScene: () => view,
    authorize: (intent, { plan }) => intent === goal && plan.kind === 'fill' &&
      plan.label === fill.label && plan.value === fill.value,
    send: action => { sent.push(action) },
    ...options,
  })
  return { controller, task, field, view, sent }
}

function prepare(task, proposal = fill) {
  const request = task.beginPlan()
  assert.ok(request)
  assert.equal(task.acceptPlan(request, proposal), true)
  const binding = task.locate()
  assert.ok(binding)
  return binding
}

test('V42 要求改回原值也拦截旧回复，重复确认同一要求不再递增', async () => {
  const { task, sent } = fixture()
  const first = task.beginPlan()
  task.revise('期望城市填上海，先别提交', 2)
  task.revise(goal, 3)
  assert.equal(task.revise('期望城市填上海，先别提交', 2), false)
  assert.equal(task.revise(goal), false)
  const latest = task.beginPlan()
  assert.equal(latest.intentVersion, 3)
  assert.equal(latest.sceneVersion, 1)
  assert.equal(task.acceptPlan(first, fill), false)
  assert.ok(task.acceptPlan(latest, fill))
  assert.equal(await task.dispatch(task.locate()), 'sent')
  assert.equal(sent.length, 1)
  assert.equal(sent[0].requestId, latest.requestId)
})

test('V43 会话 A → B → A，原窗口和控件一样也不能复用', async () => {
  const { task, view, sent } = fixture()
  const old = prepare(task)
  view.contextId = 'form-b'
  task.observe()
  view.contextId = 'form-a'
  task.observe()
  assert.equal(task.versions.sceneVersion, 3)
  assert.equal(task.plan, null)
  assert.equal(await task.dispatch(old), 'stale')
  assert.equal(task.locate(), null)
  assert.deepEqual(sent, [])
})

test('V43 无关帧更新和控件枚举顺序变化不让动作过期', async () => {
  const { task, view } = fixture()
  view.controls.push({ ...view.controls[0], id: 'f2', label: '备注' })
  const binding = prepare(task)
  for (let i = 0; i < 100; i++) {
    view.clock = i
    view.controls.reverse()
    assert.equal(task.observe(), 'same')
  }
  assert.equal(task.versions.sceneVersion, 1)
  assert.equal(await task.dispatch(binding), 'sent')
})

test('V44 重复暂停后旧恢复失效，重复派发同一候选只发送一次', async () => {
  const { task, sent } = fixture()
  const old = prepare(task)
  const first = task.pause()
  const next = task.pause('takeover')
  assert.equal(task.resume(first), false)
  assert.equal(task.resume(next), true)
  assert.equal(task.resume(next), false)
  assert.equal(await task.dispatch(old), 'stale')
  assert.equal(task.plan, null)
  const fresh = prepare(task)
  const results = await Promise.all([task.dispatch(fresh), task.dispatch(fresh)])
  assert.deepEqual(results, ['sent', 'stale'])
  assert.equal(sent.length, 1)
})

test('V45 同版本重试，旧超时和迟到回复都不能影响新请求', () => {
  for (const lateFirst of [true, false]) {
    const { task } = fixture()
    const old = task.beginPlan()
    assert.ok(task.expire(old))
    const next = task.beginPlan()
    assert.notEqual(old.requestId, next.requestId)
    assert.equal(task.expire(old), false)
    if (lateFirst) assert.equal(task.acceptPlan(old, fill), false)
    assert.ok(task.acceptPlan(next, fill))
    if (!lateFirst) assert.equal(task.acceptPlan(old, fill), false)
    assert.equal(task.expire(next), false)
    assert.equal(task.acceptPlan(next, fill), false)
    assert.equal(task.locate().requestId, next.requestId)
  }
})

test('V46 改口后已发动作仍需核验，回执与效果可以按任一顺序到达', async () => {
  for (const effectFirst of [true, false]) {
    const ack = Promise.withResolvers()
    const { task } = fixture({ send: () => ack.promise })
    const pending = task.dispatch(prepare(task))
    const record = task.pendingAction
    task.revise('期望城市填上海，先别提交')
    assert.equal(task.beginPlan(), null)
    assert.equal(task.recordEffect(record, 'unknown'), false)
    if (effectFirst) assert.ok(task.recordEffect(record, 'applied'))
    ack.resolve()
    assert.equal(await pending, 'sent')
    assert.equal(task.acknowledge(record), false)
    if (!effectFirst) {
      assert.equal(task.state, 'verifying')
      assert.equal(task.beginPlan(), null)
      assert.ok(task.recordEffect(record, 'applied'))
    }
    assert.equal(task.recordEffect(record, 'not-applied'), false)
    assert.equal(task.action(record).effect, 'applied')
    assert.equal(task.action(record).delivery, 'sent')
    assert.equal(task.beginPlan().intentVersion, 2)
  }
})

test('V47 同任务重启，旧请求、定位、恢复无效，原动作仍可记账', async () => {
  const ack = Promise.withResolvers()
  const { task: before } = fixture({ send: () => ack.promise })
  const stalePause = before.pause()
  before.resume(stalePause)
  const request = before.beginPlan()
  before.acceptPlan(request, fill)
  const binding = before.locate()
  const sending = before.dispatch(binding)
  const record = before.pendingAction
  const checkpoint = JSON.parse(JSON.stringify(before.checkpoint()))
  assert.deepEqual(checkpoint.pending.plan, fill)
  assert.equal(checkpoint.pending.intentVersion, 1)
  assert.equal(checkpoint.pending.target.contextId, 'form-a')
  assert.equal('x' in checkpoint.pending.target, false)
  assert.equal('ticket' in checkpoint, false)
  before.close()
  const { task, sent } = fixture({ checkpoint })
  task.observe()
  assert.equal(task.versions.taskId, before.versions.taskId)
  assert.notEqual(task.versions.runId, before.versions.runId)
  assert.equal(task.versions.sceneVersion, before.versions.sceneVersion)
  assert.equal(task.resume(stalePause), false)
  assert.equal(task.resume(task.suspension), false)
  assert.equal(task.acknowledge({ ...record, runId: task.versions.runId }), false)
  assert.ok(task.acknowledge(record))
  assert.equal(task.resume(task.suspension), false)
  assert.equal(task.recordEffect(record, 'applied'), false)
  assert.ok(task.recordEffect(record, 'applied', task.versions.runId))
  assert.ok(task.resume(task.suspension))
  const current = task.beginPlan()
  assert.equal(task.acceptPlan(request, fill), false)
  assert.equal(await task.dispatch(binding), 'stale')
  assert.ok(task.acceptPlan(current, fill))
  ack.resolve()
  await sending
  assert.deepEqual(sent, [])
})

test('V48 回复前、回复后和定位后依次移动窗口，一次规划只在最终位置派发', async () => {
  const { task, field, sent } = fixture()
  const request = task.beginPlan()
  field.x = 40
  const proposal = { ...fill, x: 10, y: 20, elementId: 'wrong', actionId: 'forged' }
  assert.ok(task.acceptPlan(request, proposal))
  proposal.value = '修改过的内容'
  assert.deepEqual(task.plan, fill)
  field.y = 90
  const first = task.locate()
  assert.equal(first.target.x, 40)
  assert.equal(first.target.y, 90)
  field.x = 150
  assert.equal(await task.dispatch(first), 'stale')
  assert.equal(sent.length, 0)
  assert.deepEqual(task.plan, fill)
  const fresh = task.locate()
  assert.equal(fresh.sceneVersion, 4)
  assert.equal(fresh.intentVersion, 1)
  assert.equal(await task.dispatch(fresh), 'sent')
  assert.equal(sent.length, 1)
  assert.equal(sent[0].requestId, request.requestId)
  assert.equal(sent[0].target.x, 150)
  assert.equal(sent[0].target.y, 90)
  assert.notEqual(sent[0].actionId, 'forged')
  assert.deepEqual(sent[0].plan, fill)
  assert.equal(task.plan, null)
})

test('V48 用户拖动窗口，暂停中只保留语义，点击继续仍需重新定位', async () => {
  for (const replyWhilePaused of [true, false]) {
    const { task, field, sent } = fixture()
    const request = task.beginPlan()
    if (!replyWhilePaused) task.acceptPlan(request, fill)
    const old = task.locate()
    const stopped = task.pause('takeover')
    field.x = 300
    if (replyWhilePaused) assert.ok(task.acceptPlan(request, fill))
    assert.equal(task.locate(), null)
    assert.equal(task.beginPlan(), null)
    assert.deepEqual(sent, [])
    assert.ok(task.resume(stopped))
    assert.equal(await task.dispatch(old), 'stale')
    assert.equal(await task.dispatch(task.locate()), 'sent')
    assert.equal(sent[0].target.x, 300)
    assert.equal(sent[0].requestId, request.requestId)
  }
})

test('V49 移动伴随身份、焦点、状态或原值改变时丢弃旧计划', async () => {
  const changes = [
    (v, f) => { f.id = 'replacement' },
    (v, f) => { f.value = '手改' },
    (v, f) => { f.actionable = false },
    (v, f) => { f.x = NaN },
    v => { v.appId = 'another' },
    v => { v.windowId = 'new-window' },
    v => { v.contextId = 'new-chat' },
    v => { v.focusId = 'other' },
    v => { v.selectionId = 'new selection' },
    v => { v.controls = [] },
    (v, f) => { v.controls.push({ ...f, id: 'copy' }) },
  ]
  for (const change of changes) {
    const { task, field, view, sent } = fixture()
    const binding = prepare(task)
    field.y += 100
    change(view, field)
    assert.equal(await task.dispatch(binding), 'stale')
    assert.equal(task.plan, null)
    assert.equal(task.locate(), null)
    assert.deepEqual(sent, [])
  }
})

test('V49 只接受唯一的语义目标，不执行纯坐标建议或已经满足的写入', () => {
  const { task, field, view } = fixture()
  assert.equal(task.acceptPlan(task.beginPlan(), { kind: 'click', x: 100, y: 120 }), false)
  view.controls.push({ ...field, id: 'other' })
  assert.equal(task.acceptPlan(task.beginPlan(), fill), false)
  view.controls.pop()
  field.value = fill.value
  assert.ok(task.acceptPlan(task.beginPlan(), fill))
  assert.equal(task.locate(), null)
})

test('V49 最后复查权限，拒绝模型夹带的提交操作', async () => {
  const { task, view, sent } = fixture()
  view.controls.push({ id: 'submit', label: '提交', role: 'button',
    x: 110, y: 200, actionable: true })
  const submit = prepare(task, { kind: 'click', label: '提交' })
  assert.equal(await task.dispatch(submit), 'denied')
  assert.deepEqual(sent, [])
  assert.equal(task.locate(), null)
})

test('收到回执不能解锁任务，终止后只有核验完成才释放控制器', async () => {
  const { task, controller } = fixture()
  assert.throws(() => controller.createTask(), /active/)
  await task.dispatch(prepare(task))
  const record = task.pendingAction
  task.close()
  assert.throws(() => controller.createTask(), /active/)
  assert.ok(task.recordEffect(record, 'applied'))
  assert.equal(task.state, 'stopped')
  const next = controller.createTask()
  task.close()
  assert.throws(() => controller.createTask(), /active/)
  next.close()
})

test('发送端失联时锁住未知结果，不能误作未发送', async () => {
  const { task } = fixture({ send: () => { throw Error('lost') } })
  await assert.rejects(task.dispatch(prepare(task)), /lost/)
  assert.equal(task.state, 'unknown')
  assert.equal(task.pendingAction.delivery, 'unknown')
  assert.equal(task.beginPlan(), null)
})

test('V48 最终检查发现按钮移动，自动重新定位一次，不重新规划', async () => {
  let checks = 0
  const { task, field, sent } = fixture({
    authorize: () => {
      if (++checks === 1) field.y = 75
      return true
    },
  })
  Object.assign(field, { role: 'button', label: '预览' })
  const request = task.beginPlan()
  assert.ok(task.acceptPlan(request, { kind: 'click', label: '预览', y: 20 }))
  assert.equal(await task.executePlan(request), 'sent')
  assert.equal(checks, 2)
  assert.equal(sent.length, 1)
  assert.equal(sent[0].requestId, request.requestId)
  assert.equal(sent[0].target.y, 75)
  assert.equal(await task.executePlan(request), 'stale')
})

test('V48 窗口持续移动时让出执行权，稳定后可沿用语义', async () => {
  let moving = true
  const { task, field, sent } = fixture({
    authorize: () => {
      if (moving) field.x++
      return true
    },
  })
  const request = task.beginPlan()
  task.acceptPlan(request, fill)
  assert.equal(await task.executePlan(request), 'moving')
  assert.equal(field.x, 12)
  assert.deepEqual(sent, [])
  moving = false
  assert.equal(await task.executePlan(request), 'sent')
  assert.equal(sent.length, 1)
})

test('V49 重新定位时撤权或接管，不能绕过最后一次检查', async () => {
  for (const takeover of [true, false]) {
    let checks = 0
    const { task, field, sent } = fixture({
      authorize: () => {
        if (++checks === 1) {
          field.x++
          return true
        }
        if (takeover) task.pause('takeover')
        return takeover
      },
    })
    const request = task.beginPlan()
    task.acceptPlan(request, fill)
    assert.equal(await task.executePlan(request), takeover ? 'stale' : 'denied')
    assert.deepEqual(sent, [])
    assert.equal(task.locate(), null)
  }
})

test('V49 读取目标失败即作废，恢复观察后不沿用旧位置或旧请求', async () => {
  let fail = false
  const { task, view, sent } = fixture({ readScene() {
    if (fail) throw Error('observation failed')
    return view
  } })
  const binding = prepare(task)
  fail = true
  await assert.rejects(task.dispatch(binding), /observation failed/)
  fail = false
  task.observe()
  assert.equal(await task.dispatch(binding), 'stale')
  assert.equal(task.plan, null)
  assert.deepEqual(sent, [])
})

test('V49 授权检查异常后旧凭据失效，不能在权限恢复后直接派发', async () => {
  let available = false
  const { task, sent } = fixture({ authorize() {
    if (!available) throw Error('permission unavailable')
    return true
  } })
  const old = prepare(task)
  await assert.rejects(task.dispatch(old), /permission unavailable/)
  available = true
  assert.equal(await task.dispatch(old), 'stale')
  assert.equal(task.plan, null)
  assert.deepEqual(sent, [])
})
