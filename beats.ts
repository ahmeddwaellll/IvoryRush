// Estimate the pulse from positive changes in short-window energy.
export function beatGrid(samples:Float32Array,rate:number){
  const step=Math.round(rate/100)
  const flux=new Float32Array(Math.floor(samples.length/step))
  let prev=0
  for(let i=0;i<flux.length;i++){
    let sum=0
    for(let j=i*step;j<(i+1)*step;j+=2) sum+=Math.abs(samples[j])
    flux[i]=Math.max(0,sum-prev)
    prev=sum
  }
  let period=50,best=0
  for(let lag=32;lag<=88;lag++){
    let score=0
    for(let i=lag;i<Math.min(flux.length,9000);i++){
      score+=flux[i]*(flux[i-lag]+.4*((flux[i-lag-1]||0)+flux[i-lag+1]))
    }
    if(score>best){best=score;period=lag}
  }
  if(!best) throw Error('No clear pulse detected.')
  let phase=0
  best=0
  for(let i=0;i<period;i++){
    let power=0
    for(let j=i;j<Math.min(flux.length,1600);j+=period) power+=flux[j]
    if(power>best){phase=i;best=power}
  }
  const beats=[0]
  for(let target=phase||period;target<flux.length;target+=period){
    if(target<period*.55) continue
    let peak=Math.round(target)
    const radius=Math.floor(period*.16)
    for(let j=peak-radius;j<=Math.round(target)+radius;j++)
      if(flux[j]>flux[peak]) peak=j
    beats.push(peak*step/rate)
    target+=.35*(peak-target)
  }
  if(beats.length<4) throw Error('Track is too short.')
  return beats
}
