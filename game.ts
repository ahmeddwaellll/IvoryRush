export const tune = [64,71,68,73,71,66,69,68, 61,68,76,75,71,68,66,63,
  64,68,71,78,76,73,69,71, 68,64,66,73,71,63,66,64]

export const songs=[
  {name:'Morning Glass',notes:tune,period:8,colors:['#a4d7f6','#c5c6ef','#f2bdd6']},
  {name:'Blue Current',notes:[57,64,69,72,71,64,67,62,59,66,74,71,67,62,64,60,
    57,60,64,71,76,72,67,69,65,62,59,67,64,62,60,55],period:6,colors:['#a1e3dc','#a6ccff','#d5c0ed']},
  {name:'Midnight Rush',notes:[63,70,75,78,73,66,70,61,63,71,78,82,80,75,71,66,
    68,75,71,78,73,70,66,61,58,65,68,73,70,65,61,58],period:5,colors:['#b8bdfa','#f7bfd2','#fed7b1']}
]
export const head=2.32
export class Run {
  state: 'ready'|'live'|'lost' = 'ready'
  score = 0
  position = 0
  time = 0
  holds=new Map<number,{id:number, end:number, lane:number, row:number,start:number,x:number,y:number}>()
  tiles = [{lane:1, row:0, long:false}]
  song:number
  transport?:()=>number
  private seed=0
  speed:number
  ramp:number
  constructor(song=0,speed=3,ramp=.012){
    this.song=song
    for(const ch of songs[song].name) this.seed=(31*this.seed+ch.charCodeAt(0))>>>0
    this.speed=speed
    this.ramp=ramp
    this.fill()
  }
  fill(){
    while(this.tiles.length < 9){
      const last = this.tiles.at(-1)!
      const index = this.score + this.tiles.length
      this.seed=(Math.imul(this.seed,1664525)+1013904223)>>>0
      this.tiles.push({lane:(last.lane+1+Math.floor(this.seed*3/4294967296))%4,
        row:last.row+(last.long?2:1), long:index%songs[this.song].period===3})
    }
  }
  advance(t:number){
    if(this.state !== 'live') return
    const dt = Math.max(0,t-this.time)
    this.time += dt
    this.position = this.transport?this.transport():this.position+dt*Math.min(6.8,this.speed+this.score*this.ramp)
    for(const [id,hold] of this.holds) if(this.position+1e-9>=hold.end) this.holds.delete(id)
    if(this.position > this.tiles[0].row+4-head) this.lose()
  }
  lose(){this.state='lost'; this.holds.clear()}
  release(id:number,t:number){
    this.advance(t)
    if(this.holds.has(id)) this.lose()
  }
  tap(id:number,lane:number,y:number,t:number){
    this.advance(t)
    if(this.state==='lost') return
    const tile=this.tiles[0]
    const top=head+this.position-tile.row
    if(tile.lane!==lane || y<top-(tile.long?1:0)-.08 || y>top+1.08){
      if(this.state==='live') this.lose()
      return
    }
    this.state='live'
    this.time=Math.max(this.time,t)
    if(tile.long) this.holds.set(id,{id,lane,row:tile.row,start:this.position,end:this.position+1,x:lane+.5,y})
    const notes=songs[this.song].notes
    const note=notes[this.score++%notes.length]
    this.tiles.shift()
    this.fill()
    return note
  }
}
