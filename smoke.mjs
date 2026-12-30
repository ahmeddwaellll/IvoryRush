import {chromium} from '@playwright/test'
import assert from 'node:assert/strict'
const browser=await chromium.launch({channel:'chrome'})
try {
  const page=await browser.newPage({viewport:{width:360,height:780},hasTouch:true})
  const errors=[]
  page.on('pageerror',e=>errors.push(e.message))
  await page.route('https://localhost/**',route=>{
    const path=new URL(route.request().url()).pathname
    return route.fulfill({path:'dist'+(path==='/'?'/index.html':path)})
  })
  await page.addInitScript(()=>{
    window.AudioContext=class extends AudioContext {
      constructor(...args){super(...args);window.context=this}
    }
    window.labels=[]
    const draw=CanvasRenderingContext2D.prototype.fillText
    CanvasRenderingContext2D.prototype.fillText=function(...args){
      window.labels.push(args[0])
      return draw.apply(this,args)
    }
    window.tones=0
    const start=OscillatorNode.prototype.start
    OscillatorNode.prototype.start=function(...args){
      window.tones++
      return start.apply(this,args)
    }
  })
  await page.goto('https://localhost/')
  await page.locator('article button').first().click()
  await page.waitForFunction(()=>window.labels.includes('START'))
  await page.touchscreen.tap(135,550)
  await page.waitForFunction(()=>window.labels.includes('1'))
  await page.waitForFunction(()=>window.context.currentTime>0.05,null,{timeout:3000})
  await page.touchscreen.tap(135,770)
  await page.waitForFunction(()=>window.labels.includes('Tap anywhere to retry'))
  await page.evaluate(()=>window.labels=[])
  await page.touchscreen.tap(20,450)
  await page.waitForFunction(()=>window.tones===8)
  await page.waitForFunction(()=>window.labels.includes('Score  1'),null,{timeout:3000})
  for(const name of ['Blue Current','Midnight Rush','Morning Glass']){
    await page.click('#tune')
    assert.equal(await page.locator('article').count(),3)
    await page.click('#settings')
    await page.locator('input').nth(0).fill('4')
    await page.locator('input').nth(1).fill('0')
    await page.locator('input').nth(2).fill('45')
    await page.click('#apply')
    await page.reload()
    await page.locator("article").filter({hasText:name}).getByRole("button").click()
    await page.waitForFunction(n=>window.labels.includes(n),name)
    assert.equal(await page.evaluate(()=>localStorage.tuning.split(',').slice(1).join(',')),'4,0,45')
    await page.touchscreen.tap(135,550)
    await page.waitForFunction(()=>window.tones===4)
    await page.waitForFunction(()=>window.labels.includes('Score  1'),null,{timeout:3000})
  }
  assert.deepEqual(errors,[])
  console.log('Touch, audio triggers, failure and restart passed')
} finally {await browser.close()}
