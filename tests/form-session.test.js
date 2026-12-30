import test from 'node:test'
import assert from 'node:assert/strict'
import { createController } from '../src/index.js'
import { FormSession } from '../src/form/session.js'

function sample({ ask, crossCheck, stage, checkPixels, timeout } = {}) {
  let finished = false, closed = false
  const writes = []
  const elements = [
    { id:'1', role:'textbox', label:'题名', value:'', actionable:true, x:1, y:1 },
    { id:'2', role:'textbox', label:'工作内容', value:'', actionable:true, x:2, y:1 },
    { id:'3', role:'button', label:'预览', actionable:true, x:3, y:1 },
  ]
  const order = { preview:'检查', submit:false, pages:[
    { name:'材料', next:'预览', fields:[
      { key:'title', labels:['项目名称'], value:'绘图', kind:'fill' },
      { key:'body', labels:['项目简介'], value:'仅存于本机', kind:'fill' },
    ] },
  ] }
  const surface = {
    read: () => closed ? null : { appId:'study', windowId:'lab',
      name:finished ? '检查' : '材料', contextId:finished ? 'preview' : 'fields',
      controls:finished ? [] : elements },
    preview: () => elements.slice(0,2).map(({label,value}) => ({label,value})),
    watch() {},
    prepare: () => true,
    canIssue: () => true,
    issue: ({ target, plan }) => {
      if (plan.kind === 'click') finished = true
      else {
        elements.find(x => x.id === target.id).value = plan.value
        writes.push(target.id)
      }
    },
    close: () => { closed=true },
    revoke: () => { closed=true },
  }
  const task = new FormSession({ surface, order, controller:createController(), stage, checkPixels,
    fieldChoice:{ page:0, body:'body', title:'title', candidates:['题名','工作内容'],
      mode:'labels', crossCheck, timeout, ask:ask ?? (() => 'B') } })
  return { task, writes, elements }
}

test('字段选择不包含原文，交换候选后选择仍一致才派发', async () => {
  const { task, writes, elements } = sample({ crossCheck:true, ask:question => {
    assert.equal(Object.hasOwn(question,'original'),false)
    return question.options[0] === '工作内容' ? 'A' : 'B'
  } })
  assert.equal((await task.run()).state,'COMPLETED')
  assert.deepEqual(writes,['1','2'])
  assert.equal(elements[1].value,'仅存于本机')
  assert.equal(task.status.decisions,2)
  assert.equal(task.revise({body:'另外的要求'}),false)
  assert.equal(task.resume(task.suspension),false)
})

test('恒选左侧、格式错误、超时和模型错误均不能触发写入', async () => {
  for (const ask of [()=>'A', ()=>({ submit:true }), ()=>new Promise(()=>{}), ()=>{ throw Error() }]) {
    const {task,writes} = sample({crossCheck:true,timeout:10,ask})
    assert.deepEqual((await task.run()).reasons,['ambiguous'])
    assert.deepEqual(writes,[])
    assert.equal(task.resume(task.suspension),false)
  }
})

test('阻塞中的模型不会拖住暂停，迟到的建议不能解除接管', {timeout:1000}, async () => {
  const pending = Promise.withResolvers()
  const entered = Promise.withResolvers()
  const {task,writes} = sample({ask:() => { entered.resolve(); return pending.promise }})
  const run = task.run()
  await entered.promise
  const handle = task.pause('takeover')
  assert.equal((await run).state, 'PAUSED')
  pending.resolve('B')
  assert.equal(task.resume(handle, 'voice'),false)
  assert.deepEqual(writes,[])
  assert.equal(task.resume(handle),true)
  assert.equal((await task.run()).state,'COMPLETED')
  assert.deepEqual(writes,['1','2'])
})

test('模型等待期间发生控件替换或任务撤销，禁止使用结果', async () => {
  for (const event of ['replace','revoke','cancel']) {
    const { task,writes,elements } = sample({ ask: () => {
      if (event === 'replace') elements[1].id = 'new'
      else task[event]()
      return 'B'
    } })
    const result = await task.run()
    assert.equal(result.state,event === 'cancel' ? 'CANCELLED' : 'PAUSED')
    assert.deepEqual(writes,[])
  }
})

test('确认按接收序号处理，语言改口不可增加字段或允许提交', async () => {
  const { task,elements } = sample()
  assert.equal(task.revise({body:'新值'},3),true)
  assert.equal(task.revise({body:'旧值'},2),false)
  assert.equal(task.revise({submit:'是'},4),false)
  assert.equal((await task.run()).state,'COMPLETED')
  assert.equal(elements[1].value,'新值')
})

test('图像核验期间改口、异常和取消均不得报成完成', async () => {
  for (const event of ['revise','fail','cancel']) {
    const { task } = sample({ checkPixels: async () => {
      if (event === 'revise') task.revise({body:'换个值'})
      if (event === 'fail') throw Error()
      if (event === 'cancel') task.cancel()
      return true
    } })
    const result = await task.run()
    assert.equal(result.state,event === 'cancel' ? 'CANCELLED' : 'PAUSED')
  }
})
