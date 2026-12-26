// node tests/tracking.cjs [--fixture]  (optional input for the Qt tracker)
'use strict';
const assert=require('node:assert/strict');
const T=require('../three.min.js');
global.window=global;
Date.now=()=>Date.UTC(2026,11,24);
let now=0;
global.performance={now:()=>now};
for(const part of ['Models','Targets','Field','Plan','Charts','Survey','Marine','UAVData','Signal','Track'])
    require('../MagTwin'+part+'.js');
require('../QuadPlane3000.js');

const settings={mcJre:true,trackProbe:'b',obfScale:16,obfMin:2,detectorEnabled:false};
const plan={...MagTwinPlan.defaults(),lat:35.765556,lon:119.951111,length:120,spacing:8,rows:7,
    altitude:10,speed:6,airframe:'Q3000'};
plan.targets[0].xy=[60,-24];
Object.assign(plan.targets[0].selection,{kind:'submarine',speed:.12,yaw:90});
const demo=MagTwinMarine.create(T,new T.Group(),()=>{},{surfaceZ:0},plan);
const messages=[],status={dataset:{}};
const track=MagTwinTrack.create(status,q=>messages.push(q));
const state={survey:demo.survey,demo,settings};
while(!demo.ended){
    now+=100;
    demo.step(.1);
    track.update(state);
}
assert.equal(new Set(messages.map(q=>q.id)).size,4);
assert(messages.length<=12);
for(const q of messages){
    assert.equal(q.samples.length,33);
    assert(q.samples.every(r=>r.length===5 && r.every(Number.isFinite)));
    assert(q.earth[2]<0);
    assert(!('targets' in q));
}
if(process.argv.includes('--fixture')){
    for(const q of messages)console.log(JSON.stringify(q));
    demo.dispose();
    process.exit(0);
}
const packet=messages.at(-1);
const result={epoch:packet.epoch,id:4,points:[{id:1,ms:demo.survey.latest.ms-29000,x:18,y:-3,vx:1,vy:0},
    {id:4,ms:demo.survey.latest.ms-4000,x:43,y:-3,vx:1,vy:0}]};
track.receive(result);
const item=track.update(state);
assert.equal(item.x,47);
assert.equal(status.textContent,'跟踪');
assert.equal(item.speed,1);
const drawCalls=[];
const ctx=new Proxy({globalAlpha:1},{get:(obj,key)=>obj[key]??((...v)=>drawCalls.push([key,...v]))});
track.paint(ctx,p=>[p.x,p.y],false);
assert.equal(drawCalls.filter(a=>a[0]==='arc').length,2);
assert(drawCalls.some(a=>a[0]==='setLineDash' && a[1].length));
track.receive({...result,points:[{...result.points[1],x:44}]});
now+=400;
assert.equal(track.update(state),item);
assert.equal(item.x,48);
drawCalls.length=0;
track.paint(ctx,p=>[p.x,p.y],true);
assert.equal(drawCalls.filter(a=>a[0]==='arc').length,2);
assert.equal(drawCalls.filter(a=>a[0]==='strokeRect').length,2);
// Screen-space velocity must follow the camera. The inset remains north-up.
const angle=project=>{
    drawCalls.length=0;
    const guide=track.paint(ctx,project,false);
    if(guide.at(-1)===null)return null;
    const [x,y]=guide.at(-2),[tx,ty]=guide.at(-1);
    assert(Math.abs(Math.hypot(tx-x,ty-y)-39)<1e-6);
    return Math.atan2(ty-y,tx-x);
};
const northUp=q=>[q.x,-q.y];
assert.equal(angle(northUp),0);
assert.equal(angle(q=>[q.y,q.x]),Math.PI/2);
assert.equal(angle(()=>[10,10]),null);
const camera=new T.PerspectiveCamera(48,1.6,.1,1000);
camera.up.set(0,0,1);
camera.position.set(52,-18,10);
camera.lookAt(item.x,item.y,.12);camera.updateMatrixWorld();
const oblique=q=>{
    const v=new T.Vector3(q.x,q.y,.12).project(camera);
    return [(1+v.x)*480,(1-v.y)*300];
};
const revise=(vx,vy)=>{
    track.receive({...result,points:[{...result.points[1],vx,vy}]});
    now+=400;
    return track.update(state);
};
assert.equal(revise(.3,.4).speed,.5);
assert(Math.abs(angle(northUp)-Math.atan2(-.4,.3))<1e-7);
const [x,y]=oblique(item),[x2,y2]=oblique({x:item.x+.3,y:item.y+.4});
assert(Math.abs(angle(oblique)-Math.atan2(y2-y,x2-x))<1e-7);
global.innerWidth=960;
drawCalls.length=0;
MagTwinTrack.caption(ctx,300,240,'MC-JRE',item.speed,[[280,260],[300,240],[330,215]],11);
assert(drawCalls.some(a=>a[0]==='fillText' && a[1]==='0.50 m/s' && a[3]>240));
assert.equal(revise(.03,0).speed,.03);
assert.equal(angle(northUp),null);
assert.equal(revise(0,0).speed,0);
assert.equal(angle(northUp),null);
state.stale=true;
assert.equal(revise(1,0).speed,null);
assert.equal(angle(northUp),null);
state.stale=false;
console.log('PASS: horizontal speed, caption clearance, north-up, rotated and perspective arrows, low speed and stale fixes');
// The 95% contour of [[5,4],[4,5]] has a 3:1 axis ratio, rotated 45 degrees.
const cov=[5,4,5,0,0,0,.25,0,.25],r95=Math.sqrt(-2*Math.log(.05));
const ellipse=MagTwinTrack.uncertainty(cov,0);
assert(Math.abs(ellipse.angle-Math.PI/4)<1e-9);
assert(Math.abs(ellipse.a-3*r95)<1e-9 && Math.abs(ellipse.b-r95)<1e-9);
const projected=MagTwinTrack.uncertainty([4,0,1,1,0,0,.25,0,0],2);
assert(Math.abs(projected.a-r95*Math.sqrt(7))<1e-9);
assert.equal(MagTwinTrack.uncertainty([1,2,1,0,0,0,0,0,0],0),null);
assert.equal(MagTwinTrack.uncertainty([NaN,...cov.slice(1)],0),null);
settings.trackEllipse=settings.trackCompare=true;
const count=messages.length;
track.receive({...result,covariance:cov});
now+=400;
const compared=track.update(state);
assert.deepEqual(compared.ellipse,MagTwinTrack.uncertainty(cov,4));
assert(Math.abs(compared.comparison.velocity-.88)<1e-9);
const when=demo.survey.latest.ms/1000;
assert(Math.abs(compared.comparison.position-Math.hypot(47-60-.12*when,21))<1e-8);
for(const mini of [false,true]){
    drawCalls.length=0;
    track.paint(ctx,northUp,mini);
    assert(drawCalls.filter(a=>a[0]==='lineTo').length>=63);
    assert.equal(drawCalls.filter(a=>a[0]==='arc').length,3);
}
state.comparePin={userData:{label:'D02',entry:{id:2,xy:[0,0],selection:{yaw:270,speed:1}}}};
settings.trackEllipse=false;
assert.equal(track.update(state),item);
assert.equal(item.ellipse,null);
assert.equal(item.comparison.velocity,2); // Equal speeds but opposite headings.
track.receive({...result,points:[{...result.points[1],ms:demo.survey.latest.ms-20000}]});
track.update(state);
assert(!item.expired);
assert.equal(status.textContent,'预测');
assert.equal(item.key.ms,demo.survey.latest.ms);
assert.equal(item.comparison.truth.x,-item.key.ms/1000);
settings.trackCompare=false;
assert.equal(track.update(state).comparison,null);
assert.equal(messages.length,count);
console.log('PASS: 95% ellipse, propagation, projection, simulation reference switch and time-aligned errors');
settings.trackProbe='a';
assert.equal(track.update(state),null);
track.receive(result);
assert.equal(track.update(state),null); // a stale worker completion
settings.mcJre=false;
assert.equal(track.update(state),null);
demo.dispose();

// A live scalar stream. The displayed difference, both total fields and the
// probe positions are deliberately different. A gap splits the OBF window.
const live={history:[],get latest(){return this.history.at(-1);}};
const input={survey:live,settings:{...settings,mcJre:true,trackCompare:true,obfScale:10}};
messages.length=0;
for(let i=0;i<=80;++i){
    const x=.5*i, u=(x-20)/10;
    live.history.push({ms:now+=80,seq:i,x,y:0,z:12,lat:35,lon:120,source:'LIVE',recorded:true,
        probes:[new T.Vector3(x,1,11),new T.Vector3(x,-1,11)],a:50000+20/(1+u*u)**2.5,b:51000,gap:i===40});
    track.update(input);
}
now+=1100;
track.update(input);
assert.equal(messages.filter(q=>q.samples).length,0);
track.reset();
live.history[40].gap=false;
track.update(input);
now+=1100;
track.update(input);
const pass=messages.at(-1);
assert.equal(pass.samples[16][4],50020);
assert.equal(pass.samples[16][2],1);
const end=live.latest.ms;
track.receive({epoch:pass.epoch,id:2,points:[{id:1,ms:end-50000,x:0,y:0,vx:1,vy:0},
    {id:2,ms:end-20000,x:30,y:0,vx:1,vy:0}]});
assert.equal(track.update(input).x,50);
assert.equal(track.update(input).speed,1);
assert.equal(status.textContent,'预测');
// Outlive both the original 15 s cap and the interval between accepted passes.
const advance=(ms,extra={})=>{
    now+=ms;
    live.history.push({...live.latest,ms:live.latest.ms+ms,seq:live.latest.seq+1,...extra});
    return track.update(input);
};
assert.equal(advance(15000).x,65);
now+=5000;
assert.equal(track.update(input).x,65); // paused replay, no new samples
track.receive({epoch:pass.epoch,id:3,points:[{id:3,ms:end+14000,x:64,y:4,vx:1,vy:0}]});
assert.equal(track.update(input).y,0);
const halfway=advance(160);
assert.equal(halfway.x,65.16);
assert.equal(halfway.y,2);
assert.equal(advance(160).y,4);
assert.equal(status.textContent,'跟踪');
input.stale=true;
assert.equal(advance(1000).x,65.32);
assert.equal(status.textContent,'暂停');
input.stale=false;
assert.equal(advance(1000,{y:NaN}).speed,null);
assert.equal(advance(1000,{y:0}).x,68.32);
assert.equal(advance(100,{recorded:false}).x,68.32);
assert.equal(track.update(input).speed,null);
assert.equal(track.update(input).comparison,null);
input.settings.trackProbe='b';
assert.equal(track.update(input),null);
track.receive({epoch:pass.epoch,points:result.points});
assert.equal(track.update(input),null);
console.log('PASS: OBF pass coalescing, ENU, total-field selection, gap, moving handoff, extended prediction, pause, switch and stale replies');
