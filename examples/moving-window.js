import assert from 'node:assert/strict'
import { createController } from 'computer-use-pro'

const controller = createController()
const approved = Object.freeze({ id: 'move-demo:1', kind: 'fill', label: '期望城市', value: '杭州' })
const field = { id: 'city', role: 'textbox', label: approved.label,
  actionable: true, value: '', x: 120, y: 80 }
const form = { appId: '模拟浏览器', windowId: '窗口一', contextId: '申请表 A', controls: [field] }
const writes = []
const task = controller.createVersionedTask({
  intent: approved.id,
  readScene: () => form,
  authorize: (id, { plan }) => id === approved.id && plan.kind === approved.kind &&
    plan.label === approved.label && plan.value === approved.value,
  send(action) {
    assert.equal(action.target.contextId, form.contextId)
    assert.deepEqual([action.target.x, action.target.y], [field.x, field.y])
    writes.push(action)
    field.value = action.plan.value
  },
})

console.log('离线模拟 · 使用内存表单和预设的模型回复，不连接桌面或网络。')
const request = task.beginPlan()
console.log('1. 请求填写杭州。窗口原位置为 (120, 80)。')
const suspension = task.pause('takeover')
field.x = 460
field.y = 220
const reply = { kind: 'fill', label: '期望城市', value: '杭州', x: 120, y: 80 }
assert.ok(task.acceptPlan(request, reply))
assert.equal(await task.executePlan(request), 'paused')
assert.equal(writes.length, 0)
console.log('2. 用户拖动窗口。旧位置已丢弃，等待点击继续。写入 0 次。')

assert.ok(task.resume(suspension))
assert.equal(await task.executePlan(request), 'sent')
assert.equal(writes.length, 1)
assert.equal(writes[0].requestId, request.requestId)
assert.equal(field.value, '杭州')
assert.ok(task.recordEffect(writes[0], 'applied'))
console.log('3. 点击继续。沿用同一份计划，在 (%d, %d) 写入%s并回读。', field.x, field.y, field.value)
console.log('   要求版本 %d，现场版本 %d，额外规划 0 次，写入 %d 次。',
  task.versions.intentVersion, task.versions.sceneVersion, writes.length)

// Same label, same control and same coordinates in a different document.
field.value = ''
const next = task.beginPlan()
assert.ok(task.acceptPlan(next, reply))
form.contextId = '申请表 B'
task.observe()
assert.equal(await task.executePlan(next), 'stale')
assert.equal(field.value, '')
assert.equal(writes.length, 1)
console.log('4. 对照实验。定位前换成申请表 B，即使输入框同名，也拒绝沿用 A 的计划。B 写入 0 次。')
task.close()
