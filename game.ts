export const tune = [64,71,68,73,71,66,69,68, 61,68,76,75,71,68,66,63,
  64,68,71,78,76,73,69,71, 68,64,66,73,71,63,66,64]

export class Run {
  state: 'ready'|'live'|'lost' = 'ready'
  score = 0
  position = 0
  time = 0
  hold?: {id:number, end:number, lane:number, start:number}
  tiles = [{lane:1, row:0, long:false}]
  constructor(){ this.fill() }
  fill(){
    while(this.tiles.length < 9){
      const last = this.tiles.at(-1)!
      const index = this.score + this.tiles.length
      this.tiles.push({lane:(last.lane+1+Math.floor(Math.random()*3))%4,
        row:last.row+(last.long?2:1), long:index%8===5})
    }
  }
  advance(t:number){
    if(this.state !== 'live') return
    const dt = Math.max(0,t-this.time)
    this.time += dt
    this.position += dt*Math.min(6.8,2.45+this.score*.042)
    if(this.hold && this.position >= this.hold.end) this.hold=undefined
    if(this.position > this.tiles[0].row+1.95) this.lose()
  }
  lose(){this.state='lost'; this.hold=undefined}
  release(id:number,t:number){
    this.advance(t)
    if(this.hold?.id===id) this.lose()
  }
  tap(id:number,lane:number,y:number,t:number){
    this.advance(t)
    if(this.state==='lost') return
    const tile=this.tiles[0]
    const top=3.05+this.position-tile.row
    if(tile.lane!==lane || y<top-.08 || y>top+1.08){
      if(this.state==='live') this.lose()
      return
    }
    this.state='live'
    this.time=t
    if(tile.long) this.hold={id,lane,start:this.position,end:this.position+1.05}
    const note=tune[this.score++%tune.length]
    this.tiles.shift()
    this.fill()
    return note
  }
}
