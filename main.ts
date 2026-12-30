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
let offset=0, usingAudio=false
function clock(){
  const now=performance.now()/1000
  if(audio?.state==='running'){
    if(!usingAudio) offset=now-audio.currentTime
    usingAudio=true
    return audio.currentTime+offset
  }
  usingAudio=false
  return now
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
function apply(){
  const [speed,ramp,ms]=sliders.map(s=>s.valueAsNumber)
  delay=ms/1000
  run=new Run(song.selectedIndex,speed,ramp/100)
  stage=0
  hits.length=0
  failure=-1
  palette()
}
const home=document.querySelector('main')!
const list=document.querySelector('nav')!
function library(){
  home.hidden=false
  list.replaceChildren()
  songs.forEach(({name,colors},i)=>{
    const best=Number(localStorage.getItem('best:'+name))
    const count=[25,50,100].filter(n=>best>=n).length
    const row=document.createElement('article')
    row.innerHTML=`<i style="background:linear-gradient(${colors.join(',')})"></i>
      <div><b>${name}</b><small>${['Easy','Medium','Hard'][i]} &middot; Best ${best}</small>
      <div class="stars" aria-label="${count} of 3 stars"><span>${'&#9733;'.repeat(count)}</span>${'&#9734;'.repeat(3-count)}</div></div>
      <button>Play</button>`
    row.querySelector('button')!.onclick=()=>{
      load()
      song.selectedIndex=i
      apply()
      home.hidden=true
    }
    list.append(row)
  })
}
library()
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
  e.preventDefault()
  canvas.setPointerCapture(e.pointerId)
  audio??=new AudioContext({latencyHint:'interactive'})
  if(audio.state!=='running') void audio.resume()
  const t=clock()
  const restart=run.state==='lost'
  if(restart) reset()
  const tile=run.tiles[0]
  const {x,y}=point(e)
  const lane=restart?1:Math.floor(x)
  const note=run.tap(e.pointerId,lane,restart?head+.5:y,t)
  if(note!==undefined){
    sound(audio,note)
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
  run.release(e.pointerId,clock())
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
  if(!home.hidden){requestAnimationFrame(draw);return}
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
    const hit=hits[i],p=(t-hit.t)/.16
    if(p>=1){hits.splice(i,1);continue}
    c.globalAlpha=(1-p)**2
    box(hit.lane*a,(head+run.position-hit.row)*b,a,b,'#1654ae88')
    ring(hit.x*a,hit.y*b,a*(.16+.22*p))
    c.globalAlpha=1
  }
  for(const tile of run.tiles){
    const x=tile.lane*a,y=(head+run.position-tile.row)*b
    if(y+b<0) break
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
    const {lane,start,end,x,y}=run.hold
    const p=(run.position-start)/(end-start)
    const top=(y-1)*b
    box(lane*a,top,a,b,'#09296799')
    box(lane*a,top+b*(1-p),a,b*p,'#287aff')
    box(x*a-2,top,4,b,'#bfeaff')
    ring(x*a,y*b,a*.24)
  }
  if(run.state==='lost' && savedRun!==run){
    savedRun=run
    const key='best:'+songs[run.song].name
    if(run.score>Number(localStorage.getItem(key))) localStorage.setItem(key,String(run.score))
  }
  if(run.state==='lost') box((failure<0?run.tiles[0].lane:failure)*a,0,a,h,'#ff354e66')
  const size=Math.min(w*.14,54)
  c.lineWidth=5
  c.strokeStyle=paper
  c.font='bold '+size+'px sans-serif'
  c.textAlign='center'
  c.textBaseline='middle'
  c.strokeText(String(run.score),w/2,h*.098)
  label(String(run.score),w/2,h*.098,size,blue)
  if(tune.hidden!==(run.state==='live')) tune.hidden=run.state==='live'
  if(run.state!=='live'){
    const lost=run.state==='lost'
    box(0,h*.31,w,h*.18,ink)
    label(lost?'Score  '+run.score:songs[run.song].name,w/2,h*.38,w*.08,'white')
    label(lost?'Tap anywhere to retry':'Tap START, then the lowest tile',w/2,h*.44,w*.04,'#b5ceff')
  }
  requestAnimationFrame(draw)
}
draw()
