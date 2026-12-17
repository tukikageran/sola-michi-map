// Prototype of Track.swift sampling: centripetal Catmull-Rom closed loop, resample at DS m
const DS=2;
function build(cp){
  const n=cp.length,dense=[];
  for(let i=0;i<n;i++){const p0=cp[(i-1+n)%n],p1=cp[i],p2=cp[(i+1)%n],p3=cp[(i+2)%n];
    for(let k=0;k<60;k++){const t=k/60;dense.push(cr(p0,p1,p2,p3,t))}}
  // resample by arc length
  const out=[dense[0]];let acc=0;
  for(let i=1;i<=dense.length;i++){let a=dense[i-1],b=dense[i%dense.length];let seg=Math.hypot(b[0]-a[0],b[1]-a[1]);
    while(acc+seg>=DS){const t=(DS-acc)/seg;const p=[a[0]+(b[0]-a[0])*t,a[1]+(b[1]-a[1])*t,a[2]+(b[2]-a[2])*t];out.push(p);seg-=DS-acc;a=p;acc=0}acc+=seg}
  if(Math.hypot(out[out.length-1][0]-out[0][0],out[out.length-1][1]-out[0][1])<DS*0.5)out.pop();
  const N=out.length,head=[],k=[];
  for(let i=0;i<N;i++){const a=out[(i-1+N)%N],b=out[(i+1)%N];head.push(Math.atan2(b[0]-a[0],b[1]-a[1]))}
  for(let i=0;i<N;i++){let d=head[(i+1)%N]-head[(i-1+N)%N];while(d>Math.PI)d-=2*Math.PI;while(d<-Math.PI)d+=2*Math.PI;k.push(d/(2*DS))}
  // smooth curvature
  const ks=k.map((_,i)=>{let s=0;for(let j=-5;j<=5;j++)s+=k[(i+j+N)%N];return s/11});
  return {pts:out,N,len:N*DS,k:ks,head};
}
function cr(p0,p1,p2,p3,t){ // centripetal
  const a=.5,d=(p,q)=>Math.pow(Math.hypot(q[0]-p[0],q[1]-p[1]),a)||1e-4;
  const t0=0,t1=t0+d(p0,p1),t2=t1+d(p1,p2),t3=t2+d(p2,p3);const tt=t1+(t2-t1)*t;
  const L=(A,B,ta,tb)=>A.map((v,i)=>(tb-tt)/(tb-ta)*v+(tt-ta)/(tb-ta)*B[i]);
  const A1=L(p0,p1,t0,t1),A2=L(p1,p2,t1,t2),A3=L(p2,p3,t2,t3),B1=L(A1,A2,t0,t2),B2=L(A2,A3,t1,t3);return L(B1,B2,t1,t2)}
function intersects(T,clear){ // min distance between non-neighbour samples
  let min=1e9;const P=T.pts,N=T.N;
  for(let i=0;i<N;i+=2)for(let j=i+40;j<N;j+=2){if(N-(j-i)<40)continue;const d=Math.hypot(P[i][0]-P[j][0],P[i][1]-P[j][1]);if(d<min)min=d}
  return min}
module.exports={build,intersects,DS};
if(require.main===module){
  const S=require('./stages.js');
  for(const [name,cp] of Object.entries(S)){const T=build(cp);const r=T.k.map(k=>Math.abs(k));
    const minR=1/Math.max(...r);const hist=[0,0,0,0];for(const k of r){const cu=k*480;hist[cu<2?0:cu<4?1:cu<6?2:3]++}
    console.log(name,'len',T.len.toFixed(0),'minR',minR.toFixed(0),'curve-units hist(<2,<4,<6,>=6)',hist.map(h=>(h/T.N*100).toFixed(0)+'%').join(' '),'minSep',intersects(T).toFixed(0))}
}
