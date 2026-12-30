import test from 'node:test'
import assert from 'node:assert/strict'
import { buttonPoint } from '../src/form/hit-point.js'

test('普通按钮中心被挡时只选择同一按钮内部已经命中的点', () => {
  const rect = { left: 5, top: 20, width: 40, height: 40 }
  const hit = (x,y) => x > 35 && y < 28
  assert.equal(buttonPoint(rect,hit),null)
  assert.deepEqual(buttonPoint(rect,hit,true),{x:39,y:26,center:false})
  assert.deepEqual(buttonPoint(rect,()=>true,true),{x:25,y:40,center:true})
  assert.equal(buttonPoint(rect,()=>false,true),null)
})

test('按钮没有可核实的内部坐标或命中检查返回异常值时不选点', () => {
  for (const width of [0,1,-2,NaN,Infinity]) {
    const rect = { left:0, top:1, width, height:40 }
    assert.equal(buttonPoint(rect,()=>true,true),null)
  }
  assert.equal(buttonPoint({left:0,top:1,width:18,height:12},()=>({ok:true}),true),null)
})
