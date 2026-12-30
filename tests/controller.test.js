import test from 'node:test'
import assert from 'node:assert/strict'
import { createController } from 'computer-use-pro'

test('同一控制器只允许一个任务，旧任务的重复关闭不能解锁新任务', () => {
  const live = createController()
  const first = live.createTask()
  assert.throws(() => live.createTask(), /active/)
  first.close()
  const second = live.createTask()
  first.close()
  assert.throws(() => live.createTask(), /active/)
  assert.equal(second.gate.state, 'ready')
})

test('销毁控制器后任务停止，旧引用不能重开任务', async () => {
  const live = createController()
  const { gate } = live.createTask()
  const old = gate.prepare()
  live.dispose()
  assert.equal(await gate.dispatch(old, assert.fail), 'stopped')
  assert.throws(() => live.createTask(), /disposed/)
})
