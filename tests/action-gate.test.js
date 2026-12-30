import test from 'node:test'
import assert from 'node:assert/strict'
import { ActionGate } from 'computer-use-pro/gate'
import { createController } from 'computer-use-pro'

const forbidden = () => assert.fail('不应执行旧动作')

test('暂停后旧凭据失效，恢复前后都不会误派发', async () => {
  const gate = new ActionGate()
  const stale = gate.prepare()
  gate.pause()
  gate.pause()
  assert.equal(gate.prepare(), null)
  assert.equal(await gate.dispatch(stale, forbidden), 'paused')
  assert.equal(gate.resume(), true)
  assert.equal(await gate.dispatch(stale, forbidden), 'stale')
  const writes = []
  assert.equal(await gate.dispatch(gate.prepare(), () => writes.push('new')), 'sent')
  assert.equal(await gate.dispatch(stale, () => writes.push('old')), 'stale')
  assert.deepEqual(writes, ['new'])
})

test('暂停期间没有派发，直接恢复也要拦截旧凭据', async () => {
  const gate = new ActionGate()
  const old = gate.prepare()
  gate.pause()
  gate.resume()
  assert.equal(await gate.dispatch(old, forbidden), 'stale')
})

test('拒绝跨任务、空、已用和同一批次的凭据', async () => {
  const gate = new ActionGate()
  const ticket = gate.prepare()
  const other = gate.prepare()
  for (const invalid of [new ActionGate().prepare(), null]) {
    assert.equal(await gate.dispatch(invalid, forbidden), 'stale')
  }
  assert.equal(await gate.dispatch(ticket, () => {}), 'sent')
  for (const old of [ticket, other]) assert.equal(await gate.dispatch(old, forbidden), 'stale')
})

test('发出的动作不能撤回，回执迟到时不自动解除暂停', async () => {
  const gate = new ActionGate()
  const ticket = gate.prepare()
  const ack = Promise.withResolvers()
  let calls = 0
  const pending = gate.dispatch(ticket, () => { calls++; return ack.promise })
  assert.equal(calls, 1)
  assert.equal(gate.prepare(), null)
  assert.equal(await gate.dispatch(ticket, forbidden), 'busy')
  gate.pause()
  assert.equal(gate.resume(), false)
  ack.resolve()
  assert.equal(await pending, 'sent')
  assert.equal(gate.state, 'paused')
  assert.equal(gate.resume(), true)
  assert.equal(calls, 1)
})

test('终止是单向的，旧回执和继续按钮都无法重启', async () => {
  const gate = new ActionGate()
  const ack = Promise.withResolvers()
  const pending = gate.dispatch(gate.prepare(), () => ack.promise)
  gate.stop()
  ack.resolve()
  await pending
  gate.pause()
  assert.equal(gate.resume(), false)
  assert.equal(gate.prepare(), null)
  assert.equal(await gate.dispatch(null, forbidden), 'stopped')
})

test('回执丢失时封锁当前任务，不能盲目重试', async () => {
  const gate = new ActionGate()
  await assert.rejects(gate.dispatch(gate.prepare(), () => { throw Error('lost') }), /lost/)
  assert.equal(gate.state, 'unknown')
  gate.pause()
  assert.equal(gate.resume(), false)
  assert.equal(await gate.dispatch(null, forbidden), 'unknown')
})

test('注销后迟到的错误不能重开任务', async () => {
  const gate = new ActionGate()
  const ack = Promise.withResolvers()
  const pending = gate.dispatch(gate.prepare(), () => ack.promise)
  gate.stop()
  ack.reject(Error('late'))
  await assert.rejects(pending, /late/)
  assert.equal(gate.state, 'stopped')
})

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
