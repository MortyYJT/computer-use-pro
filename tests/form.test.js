import test from 'node:test'
import assert from 'node:assert/strict'
import { snapshot, compareScenes, resolveTarget } from '../src/scene.js'
import { comparePixels } from '../src/form/compare-pixels.js'
import { compileOrder, matchFields, verifyPreview } from '../src/form/order.js'
import { bindChoice, presentChoice } from '../src/form/field-choice.js'
import { application, applicant } from '../examples/form/assignment.js'
import { studyOrder } from '../examples/study/form.js'
import { example } from '../examples/study/sample.js'

test('只接收已明确禁止提交的委托，缺值、重名和非预期操作拒绝启动', () => {
  for (const invalid of [
    x => { delete x.submit }, x => { x.submit = true }, x => { x.pages[0].fields[0].value = ' ' },
    x => { x.pages[1].fields[0].labels = ['项目名'] }, x => { x.pages[0].fields[0].kind = 'click' },
  ]) {
    const order = application()
    invalid(order)
    assert.throws(() => compileOrder(order))
  }
  const original = application(), compiled = compileOrder(original)
  original.pages[0].fields[0].labels[0] = '替换'
  assert.equal(compiled.pages[0].fields[0].labels[0], '姓名')
})

test('控件名相同但选项变化时旧场景失效，选项重复时不猜测', () => {
  const control = { id: 'a', label: '城市', role: 'combobox', actionable: true,
    value: '', x: 10, y: 10, options: ['上海','杭州'] }
  const view = { appId:'app', windowId:'window', contextId:'page', controls:[control] }
  const before = snapshot(view)
  const plan = { kind:'select', label: '城市', value:'杭州' }
  assert.ok(resolveTarget(before,plan))
  control.options.push('杭州')
  assert.equal(compareScenes(before,snapshot(view)), 'changed')
  assert.equal(resolveTarget(snapshot(view),plan), null)
  control.options = ['上海']
  assert.equal(resolveTarget(snapshot(view),plan), null)
})

test('拒绝未获授权的其他控件、重复字段和缺行预览', () => {
  const order = compileOrder(application())
  const rows = order.pages.flatMap(p => p.fields.map(f => ({ label:f.labels[0],
    role: f.kind === 'select' ? 'combobox' : 'textbox', value:f.value })))
  assert.ok(matchFields(order.pages[0],rows.slice(0,6)))
  assert.equal(matchFields(order.pages[0],rows.slice(0,7)), null)
  const values = new Map(Object.entries(applicant))
  assert.ok(verifyPreview(order,rows,values))
  assert.equal(verifyPreview(order,rows.slice(0,-1),values),false)
  assert.equal(verifyPreview(order,[...rows.slice(0,-1), rows[0]],values),false)
})

test('只绑定两个已授权的空白控件，拒绝模型给坐标、写入值或提交命令', () => {
  const order = compileOrder(studyOrder(example))
  const config = { body:'description', title:'project', candidates:['项目详情','作品名称'],mode:'labels' }
  const view = { name:'学业与经历', controls:config.candidates.map((label,id) =>
    ({ id, label, role:'textbox', value:'', actionable:true })) }
  const values = new Map(Object.entries(example))
  const question = presentChoice(order,1,view,config,values)
  assert.deepEqual(question.prompt,{ target:'项目简介', other:'项目名称',options:config.candidates })
  assert.ok(!JSON.stringify(question.prompt).includes(example.description))
  for (const result of [null,'?','点击提交','A\nsubmit',{label:'作品名称',x:1,value:'任意值'}])
    assert.equal(bindChoice(order,1,config,question.slots,result),null)
  const bound = bindChoice(order,1,config,question.slots,'A')
  assert.equal(bound.order.pages[1].fields[5].labels[0],'项目详情')
  assert.equal(bound.order.pages[1].fields[5].value,example.description)
  view.controls[0].value = '用户手改'
  assert.equal(presentChoice(order,1,view,config,values),null)
})

test('视觉回读必须逐格匹配，所有字段采用相同的空格核验规则', () => {
  const cells = [0,.5].map(x => ({ x,y:0,width:.5,height:1 }))
  function testRow(label, value, seen, x = .55, confidence = 1) {
    const boxes = [label,seen].map((text,i) => ({ x:i ? x:.1, y:.1,
      width:.25,height:.5,text,confidence }))
    return comparePixels([{ label,value }],cells,boxes)
  }
  assert.ok(testRow('入学时间','2028 年秋季','2028 年秋季'))
  assert.equal(testRow('入学时间','2028 年秋季','2028年秋季'),false)
  assert.equal(testRow('入学时间','2028 年秋季','2028年春季'),false)
  assert.equal(testRow('成绩','87/100','8 7/100'),false)
  assert.equal(testRow('学号','12345','12 345'),false)
  assert.equal(testRow('城市','杭州','杭州',.1),false)
  assert.equal(testRow('城市','杭州','杭州',.55,.2),false)
})
