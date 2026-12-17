// Prototype of RaceSim.swift (same constants) for tuning
const {build}=require('./track.js');const ST=require('./stages.js');
const VMAX=83.3,ACC=VMAX/5.5,BRK=-VMAX*1.1,HW=7,LIM=8.2,C=0.36,LAPS=3,KU=480;
const clamp=(v,a,b)=>v<a?a:v>b?b:v;
function run(cp,scale,skills,noDrift){
  const T=build(cp.map(p=>[p[0]*scale,p[1]*scale,p[2]]));const L=T.len,N=T.N,DS=2;
  const kAt=s=>T.k[Math.floor(((s%L)+L)%L/DS)%N];
  const wrap=d=>((d%L)+L*1.5)%L-L/2;
  const grid=i=>L-8-i*12;
  const P={s:grid(7),d:3.5,v:0,dist:grid(7)-L,drift:0,ddir:0,charge:0,boost:0,wall:0};
  const cars=skills.map((sk,i)=>({s:grid(i),d:i%2?3.5:-3.5,lane:i%2?3.5:-3.5,v:0,dist:grid(i)-L,skill:sk}));
  let t=0,wallT=0,driftT=0;const dt=1/60;
  while(P.dist<LAPS*L&&t<600){
    const k=kAt(P.s),sp=P.v/VMAX;
    // bot
    let ka=0;for(let a=0;a<70;a+=4){const kk=kAt(P.s+a);if(Math.abs(kk)>Math.abs(ka))ka=kk}
    let tx=clamp(Math.sign(ka)*Math.min(Math.abs(ka)*KU/5,1)*0.55*HW,-5,5);
    for(const c of cars){const dz=wrap(c.s-P.s);if(dz>0&&dz<25&&Math.abs(c.d-tx)<2.4)tx=c.d+(c.d>0?-3.2:3.2)}
    let steer=P.d<tx-.4?1:P.d>tx+.4?-1:0;
    const wantDrift=!noDrift&&(Math.abs(k)*KU>=3.2||(P.drift&&Math.abs(ka)*KU>=2))&&sp>.55;
    if(!P.drift&&wantDrift&&!steer)steer=Math.sign(k);
    let brake=0;
    if(noDrift){ // simple speed management so non-drifter is realistic
      const need=14/(Math.abs(ka)*C*VMAX+1e-6);if(P.v>need*1.05&&Math.abs(ka)*KU>2)brake=1}
    // drift state
    if(!P.drift){if(wantDrift&&steer&&sp>.35){P.drift=1;P.ddir=steer;P.charge=0}}
    else if(!wantDrift||sp<.28){if(P.charge>.5)P.boost=Math.min(.6+P.charge*.55,2.2);P.drift=0}
    let cf=C;
    if(P.drift){cf*=.48;P.d+=dt*HW*2*sp*P.ddir*(1+.9*steer*P.ddir);P.charge+=dt*sp*(Math.abs(k)*KU>=1.5?1:.35);driftT+=dt}
    else P.d+=dt*HW*2*sp*steer;
    P.d-=dt*k*P.v*P.v*cf;
    if(P.boost>0)P.boost-=dt;
    const cap=VMAX*(P.boost>0?1.18:1)*(P.drift?.965:1);
    if(brake)P.v+=BRK*dt;else P.v+=ACC*dt*(P.boost>0?2.4:1)*(P.drift?.55:1)*(1-.3*sp);
    if(P.v>cap)P.v=Math.max(cap,P.v-VMAX*.35*dt);
    if(Math.abs(P.d)>LIM){P.d=Math.sign(P.d)*LIM;if(P.v>VMAX*.3)P.v-=VMAX*.95*dt;wallT+=dt}
    for(const c of cars){const dz=wrap(c.s-P.s);if(Math.abs(dz)<4.6&&Math.abs(c.d-P.d)<2.0){if(dz>0&&P.v>c.v){P.v=c.v*.94;P.d+=(P.d>c.d?1:-1)*.3}else if(dz<=0&&c.v>P.v)c.v=P.v*.94}}
    P.s=(P.s+P.v*dt)%L;P.dist+=P.v*dt;
    for(const c of cars){let ca=0;for(let a=0;a<60;a+=6)ca=Math.max(ca,Math.abs(kAt(c.s+a))*KU);
      let tg=VMAX*c.skill*(1-ca*.018);const gap=(c.dist-P.dist)/L;tg*=1+clamp(-gap*.15,-.03,.05);
      c.v+=clamp(tg-c.v,-VMAX*.5*dt,ACC*.75*dt);c.s=(c.s+c.v*dt)%L;c.dist+=c.v*dt}
    t+=dt}
  const all=[P,...cars].sort((a,b)=>b.dist-a.dist);
  return {len:L|0,time:t.toFixed(1),rank:all.indexOf(P)+1,wall:wallT.toFixed(1),drift:driftT.toFixed(1),ai:cars.map(c=>(c.dist/L).toFixed(2)).join(',')}
}
module.exports={run};
if(require.main===module){
  const cfg={coast:[1.4,[.94,.93,.92,.91,.9,.89,.88]],canyon:[1.5,[.985,.975,.965,.955,.945,.93,.92]],harbor:[1.5,[1.02,1.01,1,.99,.975,.96,.95]]};
  for(const [n,[sc,sk]] of Object.entries(cfg))for(const nd of[false,true])console.log(n,nd?'NO-DRIFT':'drift   ',JSON.stringify(run(ST[n],sc,sk,nd)))}
