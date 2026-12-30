import test from 'node:test'
import assert from 'node:assert/strict'
import {Run,songs} from './game.ts'

function tap(r,id=1){
  return r.tap(id,r.tiles[0].lane,2.82,r.time)
}
for(const [id,song] of songs.entries()) test(song.name+' melody, ramp, holds and independent fingers over 300 notes',()=>{
  const r=new Run(id)
  let interval=0
  for(let i=0;i<300;i++){
    const tile=r.tiles[0]
    assert.equal(tap(r),song.notes[i%32])
    if(tile.long){
      r.release(2,r.time+.01)
      assert.equal(r.holds.size,1)
    }
    const dt=(r.tiles[0].row-r.position)/Math.min(6.8,r.speed+r.score*r.ramp)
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
      while(r.score<4){
        r.advance(r.time+1/(r.speed+r.score*r.ramp))
        tap(r)
      }
      r.release(1,r.time+.03)
    }
    assert.equal(r.state,'lost')
    assert.equal(r.tap(1,1,2.82,3),undefined)
  }
})

test('upper trail accepts touch and completes after one row at fixed speed',()=>{
  const r=new Run(1,4,0)
  for(let i=0;i<3;i++){
    tap(r)
    r.advance(r.time+.25)
  }
  assert.ok(r.tiles[0].long)
  assert.ok(r.tap(7,r.tiles[0].lane,1.5,r.time))
  r.release(8,r.time+.2)
  assert.equal(r.holds.size,1)
  r.release(7,1)
  assert.equal(r.state,'live')
  assert.equal(r.holds.size,0)
})

import {beatGrid} from './beats.ts'
test('steady 120 BPM pulses align a playback-driven run',()=>{
  const data=new Float32Array(80000)
  for(let i=0;i<data.length;i+=4000) data.fill(1,i,i+80)
  const beats=beatGrid(data,8000)
  assert.equal(beats.length,20)
  assert.equal(beats[7],3.5)
  const r=new Run()
  tap(r)
  r.transport=()=>1
  r.advance(4)
  assert.equal(r.position,1)
  assert.throws(()=>beatGrid(new Float32Array(80000),8000))
})

test('overlapping holds keep separate fingers and reject the first early lift',()=>{
  const r=new Run(2,1,0)
  const press=(id,y,t)=>assert.ok(r.tap(id,r.tiles[0].lane,y,t))
  for(let i=0;i<3;i++) press(i,2.82-i,0)
  press(1,3.99,4.66)
  for(let i=0;i<4;i++) press(i+2,3.44-i,5.62)
  press(6,.01,5.62)
  assert.equal(r.holds.size,2)
  r.release(1,5.63)
  assert.equal(r.state,'lost')
})
test('exact boundary releases tolerate floating point error',()=>{
  const r=new Run(0,6.3,0)
  for(let i=0;i<3;i++) r.tap(i,r.tiles[0].lane,2.82-i,0)
  const t=1.1800000000000002/6.3
  r.tap(5,r.tiles[0].lane,.5,t)
  assert.equal(r.holds.size,1)
  r.release(5,t+1/6.3)
  assert.equal(r.state,'live')
})

test('scrolling never moves or dismisses a held contact',()=>{
  const r=new Run(0,3,0)
  for(let i=0;i<4;i++){r.advance(i/3);tap(r)}
  const contact=r.holds.get(1)
  contact.x=0.01
  contact.y=2.41
  r.advance(1.6)
  assert.deepEqual([r.holds.get(1).x,r.holds.get(1).y],[0.01,2.41])
  r.release(1,1.6)
  assert.equal(r.holds.size,0)
})
