import {Capacitor,registerPlugin} from '@capacitor/core'
import {beatGrid} from './beats.ts'

export type Track={id:string,name:string}
type Files={items:Track[],cancelled?:boolean}
const folder=registerPlugin<{
  pick():Promise<Files>
  scan():Promise<Files>
  prepare(options:{id:string}):Promise<{path:string,cover?:string}>
}>('MusicFolder')

async function palette(art:string){
  const img=new Image()
  img.src='data:image/jpeg;base64,'+art
  await img.decode()
  const c=document.createElement('canvas').getContext('2d')!
  c.drawImage(img,0,0,16,16)
  const pixels=c.getImageData(0,0,16,16).data
  const bins=new Map<number,number>()
  for(let i=0;i<pixels.length;i+=4){
    const key=(pixels[i]>>5)*64+(pixels[i+1]>>5)*8+(pixels[i+2]>>5)
    bins.set(key,(bins.get(key)||0)+1)
  }
  const colors=[...bins].sort((a,b)=>b[1]-a[1]).slice(0,3).map(([key])=>
    'rgb('+[64,8,1].map(n=>157+Math.floor(key/n)%8*13).join(',')+')')
  return colors.length===3?colors:undefined
}
export async function prepare(id:string){
  const {path,cover}=await folder.prepare({id})
  const response=await fetch(Capacitor.convertFileSrc(path)+'?t='+Date.now(),{cache:'no-store'})
  if(!response.ok) throw Error('Cannot open this file.')
  const buffer=await new OfflineAudioContext(2,1,24000).decodeAudioData(await response.arrayBuffer())
  const beats=beatGrid(buffer.getChannelData(0),buffer.sampleRate)
  const colors=cover?await palette(cover).catch(()=>undefined):undefined
  return {buffer,beats,colors,cover}
}
export function mountFolder(show:(tracks:Track[])=>void){
  const button=document.querySelector<HTMLButtonElement>('#folder')!
  const status=document.querySelector<HTMLElement>('#status')!
  async function scan(pick:boolean){
    button.disabled=true
    try{
      const data=await (pick?folder.pick():folder.scan())
      if(!data.cancelled){
        show(data.items.sort((a,b)=>a.name.localeCompare(b.name)))
        status.textContent=data.items.length?data.items.length+' local tracks':pick?'No supported tracks found.':''
      }
    }catch{status.textContent='Choose a music folder to restore access.'}
    finally{button.disabled=false}
  }
  button.onclick=()=>void scan(true)
  if(Capacitor.isNativePlatform()) void scan(false)
}
