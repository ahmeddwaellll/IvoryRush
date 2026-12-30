import {Run} from './game.ts'

const canvas=document.querySelector('canvas')!
const c=canvas.getContext('2d',{alpha:false})!
let w=0,h=0,run=new Run(), audio:AudioContext|undefined
let last=-1,hit=0, failure=-1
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
}
resize()
window.addEventListener('resize',resize)

function sound(a:AudioContext,n:number){
  const t=a.currentTime
  for(const [partial,volume,decay] of [[1,.23,.42],[2,.085,.19],[3.004,.038,.1],[5.01,.02,.055]]){
    const o=a.createOscillator(),g=a.createGain()
    o.frequency.value=440*2**((n-69)/12)*partial
    g.gain.setValueAtTime(0,t)
    g.gain.linearRampToValueAtTime(volume,t+.003)
    g.gain.exponentialRampToValueAtTime(.0001,t+decay*2)
    o.connect(g).connect(a.destination)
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
  if(restart) run=new Run()
  const lane=restart?1:Math.floor(e.clientX*4/w)
  const note=run.tap(e.pointerId,lane,restart?3.5:e.clientY*5/h,t)
  if(note!==undefined){
    sound(audio,note)
    last=lane
    hit=t
    failure=-1
  }else failure=lane
}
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
function draw(){
  const t=clock()
  run.advance(t)
  const a=w/4,b=h/5
  box(0,0,w,h,paper)
  for(let i=1;i<4;i++) box(a*i,0,1,h,'#cdd5e4')
  if(last>=0 && t-hit<.15){
    c.globalAlpha=.22*(1-(t-hit)/.15)
    box(last*a,0,a,h,blue)
    c.globalAlpha=1
  }
  for(const tile of run.tiles){
    const x=tile.lane*a,y=(3.05+run.position-tile.row)*b
    if(y+b<0) continue
    const start=tile.row===0
    if(tile.long) box(x+a*.26,y-b,a*.48,b+16,blue,12)
    box(x+3,y+3,a-6,b-6,start?blue:ink,9)
    if(start) label('START',x+a/2,y+b/2,a*.18,'white')
    if(tile.long){
      box(x+a*.43,y+12,a*.14,b*.25,blue,8)
      label('HOLD',x+a/2,y+b*.62,a*.17,'white')
    }
  }
  if(run.hold){
    const {lane,start,end}=run.hold
    const p=(end-run.position)/(end-start)
    box(lane*a+4,h*(1-p),a-8,h*p,blue,8)
  }
  if(run.state==='lost') box((failure<0?run.tiles[0].lane:failure)*a,0,a,h,'#ff354e66')
  const size=Math.min(w*.115,54)
  c.lineWidth=5
  c.strokeStyle=paper
  c.font='bold '+size+'px sans-serif'
  c.textAlign='center'
  c.textBaseline='middle'
  c.strokeText(String(run.score),w/2,h*.098)
  label(String(run.score),w/2,h*.098,size,blue)
  if(run.state!=='live'){
    const lost=run.state==='lost'
    box(0,h*.31,w,h*.18,ink)
    label(lost?'Score  '+run.score:'IVORY RUSH',w/2,h*.38,w*.08,'white')
    label(lost?'Tap anywhere to retry':'Tap START, then the lowest tile',w/2,h*.44,w*.04,'#b5ceff')
  }
  requestAnimationFrame(draw)
}
draw()
