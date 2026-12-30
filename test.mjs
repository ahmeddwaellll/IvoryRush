import test from 'node:test'
import assert from 'node:assert/strict'
import {Run,tune} from './game.ts'

function tap(r,id=1){
  return r.tap(id,r.tiles[0].lane,3.55,r.time)
}
test('melody, ramp, holds and independent fingers over 300 notes',()=>{
  const r=new Run()
  let interval=0
  for(let i=0;i<300;i++){
    const tile=r.tiles[0]
    assert.equal(tap(r),tune[i%32])
    if(tile.long){
      r.release(2,r.time+.01)
      assert.ok(r.hold)
    }
    const dt=(r.tiles[0].row-r.position)/Math.min(6.8,2.45+r.score*.042)
    if(!i) interval=dt
    if(i===299) assert.ok(dt<interval)
    r.advance(r.time+dt)
    r.release(1,r.time)
    assert.equal(r.state,'live')
  }
})
test('invalid taps, misses, early hold release',()=>{
  for(const kind of ['lane','position','miss','release']){
    const r=new Run()
    r.tap(1,0,0,0)
    assert.equal(r.state,'ready')
    tap(r)
    if(kind==='lane') r.tap(2,1,2.55,0)
    if(kind==='position') r.tap(2,r.tiles[0].lane,4,0)
    if(kind==='miss') r.advance(2)
    if(kind==='release'){
      while(r.score<6){
        r.advance(r.time+1/(2.45+r.score*.042))
        tap(r)
      }
      r.release(1,r.time+.03)
    }
    assert.equal(r.state,'lost')
    assert.equal(r.tap(1,1,3.55,3),undefined)
  }
})
