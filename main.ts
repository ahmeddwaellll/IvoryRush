import {mountFolder,prepare,type Track} from './folder.ts'
import {Run,head,songs} from './game.ts'

const canvas=document.querySelector('canvas')!
const c=canvas.getContext('2d',{alpha:false})!
let w=0,h=0,run=new Run(), audio:AudioContext|undefined
let failure=-1
const hits:{lane:number,row:number,t:number,x:number,y:number}[]=[]
let gradients:CanvasGradient[]=[]
let stage=0, changed=0
function palette(){
  const colors=songs[run.song].colors
  gradients=colors.map((color,i)=>{
    const g=c.createLinearGradient(0,0,w*.3,h)
    g.addColorStop(0,color)
    g.addColorStop(1,colors[(i+1)%3])
    return g
  })
}
const blue='#135bff', ink='#101522', paper='#f7f9ff'
const results=document.querySelector<HTMLElement>('#results')!
const clock=()=>performance.now()/1000
function eventTime(e:PointerEvent){
  const now=clock()
  return Math.max(run.time,Math.min(now,Math.max(now-.05,e.timeStamp/1000)))
}
function unlock(){
  audio??=new AudioContext({latencyHint:'interactive'})
  if(audio.state!=='running') void audio.resume()
  return audio
}
function resize(){
  w=canvas.clientWidth
  h=canvas.clientHeight
  const scale=Math.min(devicePixelRatio,2)
  canvas.width=w*scale
  canvas.height=h*scale
  c.setTransform(scale,0,0,scale,0,0)
  palette()
}
const tune=document.querySelector<HTMLButtonElement>('#tune')!
const panel=document.querySelector('dialog')!
const song=document.querySelector('select')!
songs.forEach(s=>song.add(new Option(s.name)))
const sliders=Array.from(document.querySelectorAll('input'))
const outputs=document.querySelectorAll('output')
let delay=0
function update(){
  const [speed,ramp,ms]=sliders.map(s=>s.value)
  outputs[0].value=speed+' rows/s'
  outputs[1].value='+'+ramp+' rows/s per 100'
  outputs[2].value=ms+' ms'
}
function load(){
  const saved=localStorage.getItem('tuning')?.split(',')
  song.selectedIndex=Number(saved?.[0]??0)
  sliders.forEach((s,i)=>s.value=saved?.[i+1]??s.defaultValue)
  update()
}
function apply(index=song.selectedIndex){
  const [speed,ramp,ms]=sliders.map(s=>s.valueAsNumber)
  delay=ms/1000
  run=new Run(index,speed,ramp/100)
  stage=0
  hits.length=0
  failure=-1
  palette()
}
const home=document.querySelector('main')!
const list=document.querySelector('nav')!
const builtins=songs.length
let tracks:Track[]=[]
const covers=new Map<string,string>()
let local:Awaited<ReturnType<typeof prepare>>|undefined
let source:AudioBufferSourceNode|undefined
let finished=false
function stopTrack(){
  if(source){source.onended=null;source.stop();source.disconnect();source=undefined}
}
function startTrack(ctx:AudioContext){
  if(!local) return
  stopTrack()
  const {buffer,beats}=local
  source=ctx.createBufferSource()
  source.buffer=buffer
  source.connect(ctx.destination)
  const origin=ctx.currentTime+delay
  let i=0
  run.transport=()=>{
    const elapsed=Math.max(0,ctx.currentTime-origin)
    while(i+1<beats.length && beats[i+1]<=elapsed) i++
    return i+(elapsed-beats[i])/Math.max(.01,(beats[i+1]??buffer.duration)-beats[i])
  }
  source.onended=()=>{finished=true;run.lose()}
  source.start(origin)
}
function scoreKey(i:number){return 'best:'+(tracks[i-builtins]?.id??songs[i].name)}
function library(){
  stopTrack()
  local=undefined
  tune.hidden=true
  results.hidden=true
  home.hidden=false
  list.replaceChildren()
  songs.forEach(({name,colors},i)=>{
    const best=Number(localStorage.getItem(scoreKey(i)))
    const count=[25,50,100].filter(n=>best>=n).length
    const row=document.createElement('article')
    row.innerHTML=`<i style="background:linear-gradient(${colors.join(',')})"></i>
      <div><b></b><small>${['Easy','Medium','Hard'][i]??'Local'} &middot; Best ${best}</small>
      <div class="stars" aria-label="${count} of 3 stars"><span>${'&#9733;'.repeat(count)}</span>${'&#9734;'.repeat(3-count)}</div></div>
      <button>Play</button>`
    row.querySelector('b')!.textContent=name
    const cover=covers.get(scoreKey(i))
    if(cover){
      const art=new Image(46,46)
      art.alt=''
      art.src=cover
      row.querySelector('i')!.replaceWith(art)
    }
    const play=row.querySelector('button')!
    play.onclick=async()=>{
      if(list.inert) return
      unlock()
      load()
      finished=false
      if(i>=builtins){
        const pick=document.querySelector<HTMLButtonElement>('#folder')!
        list.inert=true
        pick.disabled=true
        play.textContent='Loading'
        try{
          local=await prepare(tracks[i-builtins].id)
          if(local.cover){
            if(covers.size>=24) covers.delete(covers.keys().next().value!)
            covers.set(scoreKey(i),'data:image/jpeg;base64,'+local.cover)
          }
          if(local.colors) songs[i].colors=local.colors
        }catch(err){
          play.textContent='Retry'
          row.querySelector('small')!.textContent=err instanceof Error?err.message:'Cannot open track'
          return
        }finally{list.inert=false;pick.disabled=false}
      }
      apply(i)
      home.hidden=true
      requestAnimationFrame(draw)
    }
    list.append(row)
  })
}
library()
mountFolder(items=>{
  tracks=items
  songs.length=builtins
  for(const track of items){
    let hash=0
    for(const ch of track.name) hash=(hash*31+ch.charCodeAt(0))>>>0
    songs.push({name:track.name.replace(/[.][^.]+$/,''),notes:[0],period:8,colors:songs[hash%builtins].colors})
  }
  if(!home.hidden) library()
})
tune.onclick=library
document.querySelector<HTMLButtonElement>('#settings')!.onclick=()=>{load();panel.showModal()}
panel.oninput=update
document.querySelector<HTMLButtonElement>('#defaults')!.onclick=()=>{
  sliders.forEach(s=>s.value=s.defaultValue)
  update()
}
document.querySelector<HTMLButtonElement>('#apply')!.onclick=()=>{
  localStorage.setItem('tuning',[song.selectedIndex,...sliders.map(s=>s.value)].join(','))
  apply()
  panel.close()
}
load()
apply()
resize()
window.addEventListener('resize',resize)

function sound(a:AudioContext,n:number){
  const t=a.currentTime+delay
  for(const [partial,volume,decay] of [[1,.23,.42],[2,.085,.19],[3.004,.038,.1],[5.01,.02,.055]]){
    const o=a.createOscillator(),g=a.createGain()
    o.frequency.value=440*2**((n-69)/12)*partial
    g.gain.setValueAtTime(0,t)
    g.gain.linearRampToValueAtTime(volume*.72,t+.003)
    g.gain.exponentialRampToValueAtTime(.0001,t+decay*2)
    o.connect(g).connect(a.destination)
    o.onended=()=>{o.disconnect();g.disconnect()}
    o.start(t)
    o.stop(t+decay*2)
  }
}
canvas.onpointerdown=e=>{
  if(run.state==="lost") return
  press(e,false)
}
results.querySelector("button")!.onclick=()=>press(new PointerEvent("pointerdown"),true)
function press(e:PointerEvent,restart:boolean){
  e.preventDefault()
  if(!restart) canvas.setPointerCapture(e.pointerId)
  const ctx=unlock()
  const t=eventTime(e)
  results.hidden=true
  if(restart) reset()
  const tile=run.tiles[0]
  if(local && tile.row>=local.beats.length) return
  const {x,y}=point(e)
  const lane=restart?1:Math.floor(x)
  const note=run.tap(e.pointerId,lane,restart?head+.5:y,t)
  if(note!==undefined){
    if(local){
      if(run.score===1){finished=false;startTrack(ctx)}
    }else sound(ctx,note)
    if(tile.long) move(e)
    else hits.push({lane,row:tile.row,t,x:restart?1.5:x,y:restart?head+.5:y})
    if(run.score%100===0){stage++;changed=t}
    failure=-1
  }else failure=lane
}
function reset(){
  run=new Run(run.song,run.speed,run.ramp)
  stage=0
  hits.length=0
  failure=-1
}
function point(e:PointerEvent){
  const rect=canvas.getBoundingClientRect()
  return {x:Math.max(0,Math.min(3.999,(e.clientX-rect.left)*4/rect.width)),
    y:Math.max(0,Math.min(4,(e.clientY-rect.top)*4/rect.height))}
}
function move(e:PointerEvent){
  const hold=run.hold
  if(hold && e.pointerId===hold.id){
    const {x,y}=point(e)
    hold.x=Math.min(hold.lane+.95,Math.max(hold.lane+.05,x))
    hold.y=y
  }
}
canvas.onpointermove=move
canvas.onpointerup=canvas.onpointercancel=e=>{
  if(audio?.state==='suspended') void audio.resume()
  run.release(e.pointerId,eventTime(e))
}
document.onvisibilitychange=()=>{
  if(document.hidden && run.state==='live') run.lose()
}
function box(x:number,y:number,width:number,height:number,color:string,r=0){
  c.fillStyle=color
  if(!r) c.fillRect(x,y,width,height)
  else {c.beginPath();c.roundRect(x,y,width,height,r);c.fill()}
}
function label(s:string,x:number,y:number,size:number,color:string){
  c.fillStyle=color
  c.font='bold '+size+'px sans-serif'
  c.textAlign='center'
  c.textBaseline='middle'
  c.fillText(s,x,y)
}
function ring(x:number,y:number,r:number){
  c.beginPath()
  c.arc(x,y,r,0,Math.PI*2)
  c.strokeStyle=blue
  c.lineWidth=7
  c.stroke()
  c.strokeStyle='white'
  c.lineWidth=3
  c.stroke()
  c.beginPath()
  c.arc(x,y,r*.25,0,Math.PI*2)
  c.fillStyle='white'
  c.fill()
}
let savedRun:Run|undefined
function draw(){
  if(!home.hidden) return
  const t=clock()
  run.advance(t)
  const a=w/4,b=h/4
  const mix=Math.min(1,(t-changed)/3)
  if(stage && mix<1){
    c.fillStyle=gradients[(stage-1)%3]
    c.fillRect(0,0,w,h)
    c.globalAlpha=mix*mix*(3-2*mix)
  }
  c.fillStyle=gradients[stage%3]
  c.fillRect(0,0,w,h)
  c.globalAlpha=1
  for(let i=1;i<4;i++) box(a*i-.5,0,1,h,'#ffffffcc')
  for(let i=hits.length-1;i>=0;i--){
    const hit=hits[i],p=(t-hit.t)/.20
    if(p>=1){hits.splice(i,1);continue}
    c.globalAlpha=1-p
    box(hit.lane*a,(head+run.position-hit.row)*b,a,b,'#1252ac99')
    box(hit.lane*a,(head+run.position-hit.row)*b,a,3,'white')
    c.beginPath()
    c.arc(hit.x*a,hit.y*b,a*.115,0,Math.PI*2)
    c.fillStyle='white'
    c.fill()
    c.globalAlpha=(1-p)**3
    ring(hit.x*a,hit.y*b,a*(.12+.19*p))
    c.globalAlpha=1
  }
  for(const tile of run.tiles){
    const x=tile.lane*a,y=(head+run.position-tile.row)*b
    if(y+b<0 || (local && tile.row>=local.beats.length)) break
    const start=tile.row===0
    box(x,y,a,b,start?blue:'#000')
    if(start) label('START',x+a/2,y+b/2,a*.18,'white')
    if(tile.long){
      const g=c.createLinearGradient(0,y-b,0,y+.3*b)
      g.addColorStop(0,'#1457db')
      g.addColorStop(1,'black')
      c.fillStyle=g
      c.fillRect(x,y-b,a,1.4*b)
      box(x+a/2-2,y-.85*b,4,1.35*b,'#89c5ff')
      ring(x+a/2,y+b/2,a*.22)
    }
  }
  if(run.hold){
    const {lane,row,start,end,x,y}=run.hold
    const p=(run.position-start)/(end-start)
    const top=(head+run.position-row-1)*b
    const radius=a*.22
    const cx=Math.max(lane*a+radius+4,Math.min((lane+1)*a-radius-4,x*a))
    const cy=Math.max(radius+5,Math.min(h-radius-5,y*b))
    const bottom=Math.max(top+2*b,cy+radius+5)
    box(lane*a,top,a,bottom-top,'#020713')
    box(lane*a,bottom-(bottom-top)*p,a,(bottom-top)*p,'#165bde')
    box(cx-2,top,4,cy-top,'#8accff')
    ring(cx,cy,radius)
  }
  if(run.state==='lost' && savedRun!==run){
    savedRun=run
    stopTrack()
    results.querySelector('span')!.textContent=finished?'Song complete':'Game over'
    const key=scoreKey(run.song)
    if(run.score>Number(localStorage.getItem(key))) localStorage.setItem(key,String(run.score))
    const best=Number(localStorage.getItem(key))
    const count=[25,50,100].filter(n=>run.score>=n).length
    results.querySelector('strong')!.textContent=String(run.score)
    results.querySelector('em')!.textContent=String.fromCharCode(9733).repeat(count)+String.fromCharCode(9734).repeat(3-count)
    results.querySelector('b')!.textContent='Best  '+best
    results.hidden=false
  }
  if(run.state==='lost') box((failure<0?run.tiles[0].lane:failure)*a,0,a,h,'#ff354e66')
  const size=Math.min(w*.115,50)
  c.lineWidth=3
  c.strokeStyle=paper
  c.font='bold '+size+'px sans-serif'
  c.textAlign='center'
  c.textBaseline='middle'
  if(run.state!=='lost') c.strokeText(String(run.score),w/2,h*.098)
  if(run.state!=='lost') label(String(run.score),w/2,h*.098,size,blue)
  if(tune.hidden!==(run.state==='live')) tune.hidden=run.state==='live'
  if(run.state==='ready'){
    box(w*.06,h*.31,w*.88,h*.17,ink,22)
    const title=songs[run.song].name
    label(title.length>20?title.slice(0,18)+'...':title,w/2,h*.375,Math.min(w*.073,w*1.25/title.length* Math.max(1,title.length/20)),'white')
    label('Tap START to play',w/2,h*.435,w*.04,'#bdceff')
  }
  requestAnimationFrame(draw)
}
