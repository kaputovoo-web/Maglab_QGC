// node tests/simulation.cjs [batches.jsonl]  (optional native recorder fixture)
'use strict';
const assert=require('node:assert/strict');
const T=require('../three.min.js');
global.window=global;
Date.now=()=>Date.UTC(2026,11,24);
for(const name of ['Models','Targets','Field','Plan','Charts','Survey','Marine','UAVData'])
    require('../MagTwin'+name+'.js');
require('../QuadPlane3000.js');
const {sourcePosition}=MagTwinField;
const p={...MagTwinPlan.defaults(),lat:35.765556,lon:119.951111,airframe:'Q3000',
    length:160,spacing:10,rows:9,bearing:90,altitude:15,speed:18};
const target=p.targets[0];
target.xy=MagTwinPlan.frame(p).local(119.9519957,35.7651955);
target.selection={kind:'sphere',depth:5,yaw:0,chi:2,volume:2,speed:0,momentNED:[300,-100,1200]};
function preview(plan,entry){
    const generator=MagTwinMarine.response(T,plan,entry);
    let step;
    do{step=generator.next();}while(!step.done);
    return step.value;
}
const trace=preview(p,target);
assert(!trace.approximate);
assert.equal(trace.values[0].length,1740);
assert.equal(Math.max(...trace.values[0]).toFixed(2),'24.77');
assert.equal(Math.max(...preview({...p,altitude:25},target).values[0]).toFixed(2),'8.50');
assert.equal(Math.max(...preview(p,{...target,selection:{...target.selection,chi:0}}).values[0]).toFixed(2),'22.41');
console.log('PASS: channel preview, 15/25 m altitude and susceptibility');
const packets=[],before=console.info;
console.info=line=>packets.push(line);
const demo=MagTwinMarine.create(T,new T.Group(),()=>{},{surfaceZ:0},p,true,true);
demo.step(87);
const count=demo.survey.history.length;
assert.equal(count,1740);
assert(demo.ended);
const time=demo.time;
demo.step(10);demo.finish();
assert.equal(demo.time,time);
assert.equal(demo.survey.history.length,count);
const rows=packets.filter(line=>line.includes(':rows:')).map(line=>line.split(':')[3]);
const samples=rows.flatMap(str=>JSON.parse(str));
assert.equal(samples.length,count);
assert(packets.every(s=>s.length<=16384));
assert.deepEqual(packets.filter(s=>s.includes(':record:')),['MAGTWIN_SIM:'+demo.token+':record:1740']);
for(const [i,f] of demo.survey.history.entries()){
    assert.equal(trace.values[0][i],f.aResidual);
    assert.equal(trace.values[1][i],f.bResidual);
    assert.equal(trace.values[2][i],f.d);
    const q=demo.project(samples[i][1],samples[i][2],0);
    assert(Math.hypot(f.lon-q.x,f.lat-q.y)<1e-6);
    assert.equal(samples[i][0],i);
    assert.deepEqual(samples[i].slice(4,10),f.axes);
}
if(process.argv[2])require('fs').writeFileSync(process.argv[2],rows.join('\n')+'\n',{flag:'wx'});
console.log('PASS: frozen final frame, one terminal event, WGS84 and 1740 dual-probe samples');
const sub={...target.selection,kind:'submarine',yaw:45,speed:1.7,downSpeed:.4,motion:'wander'};
assert(MagTwinTargets.validSource(sub));
assert(!MagTwinTargets.validSource({...sub,kind:'ship'}));
assert(!MagTwinTargets.validSource({...sub,kind:'wreck',downSpeed:0}));
assert(!MagTwinTargets.validSource({...sub,motion:'bad'}));
const old=demo.token;
demo.editTarget(demo.target,sub);
assert(!demo.ended && demo.token!==old);
const response=preview(p,target);
demo.step(25);
const pin=demo.target.userData.source,again=sourcePosition(structuredClone(target),25);
assert.deepEqual(pin,again);
assert.equal(pin.z,-15);
assert.notEqual(pin.heading,45);
const next=sourcePosition(target,25.001);
assert(Math.abs(Math.hypot(next.x-pin.x,next.y-pin.y)*1000-sub.speed)<1e-6);
assert.equal(sourcePosition(target,300).z,-120);
assert.equal(sourcePosition({...target,selection:{...sub,downSpeed:-.5}},25).z,-.001);
assert.equal(response.values[0][500],demo.survey.latest.aResidual);
demo.dispose();
console.info=before;
console.log('PASS: deterministic turns, constant speed, depth limits, synchronized preview and model position');

// One right-angle path with a non-zero anchor. Query out of order to cover
// preview sampling, replay and independent targets sharing the same track.
{
    const source={...sub,track:[[0,3],[4,3]],motion:'drawn',shuttle:false,speed:2};
    const t={id:3,xy:[10,-4],selection:source};
    assert(MagTwinTargets.validSource(source));
    assert(!MagTwinTargets.validSource({...source,track:[]}));
    assert(!MagTwinTargets.validSource({...source,track:[[0,0]]}));
    assert(!MagTwinTargets.validSource({...source,track:[[1,2],[1,2]]}));
    assert(!MagTwinTargets.validSource({...source,track:[[1,NaN]]}));
    assert(!MagTwinTargets.validSource({...source,track:Array.from({length:257},(_,i)=>[i+1,0])}));
    assert.throws(()=>MagTwinPlan.route({...p,targets:[{...t,xy:[4999,0]}]}));
    assert.deepEqual(sourcePosition(t,8),{x:14,y:-1,z:-8.2,heading:90});
    assert.deepEqual(sourcePosition(t,1),{x:10,y:-2,z:-5.4,heading:0});
    assert.deepEqual(sourcePosition(t,2),{x:11,y:-1,z:-5.8,heading:90});
    const ship={id:4,xy:[-6,1],selection:{...source,kind:'ship',shuttle:true,downSpeed:0,depth:null}};
    assert(MagTwinTargets.validSource(ship.selection));
    const back=sourcePosition(ship,4);
    assert.equal(back.x,-3);
    assert.equal(back.y,4);
    assert.equal(back.heading,270);
    assert.deepEqual(sourcePosition(ship,7),sourcePosition(ship,0));
    const {referenceMotion,referenceTrail}=MagTwinField;
    assert.equal(referenceMotion(t,1).vy,2);
    assert.equal(referenceMotion(t,2).vx,2);
    assert.equal(referenceMotion(t,3.5).vx,0);
    assert.equal(referenceMotion(ship,4).vx,-2);
    assert.deepEqual(referenceTrail(t,2).map(q=>[q.x,q.y]),[[10,-4],[10,-1],[11,-1]]);
    assert.equal(referenceTrail(ship,70).length,3);
    const movingPlan={...p,targets:[t,ship]};
    const predicted=preview(movingPlan,t);
    const run=MagTwinMarine.create(T,new T.Group(),()=>{},{surfaceZ:0},{...p,targets:[t]},false,false);
    run.step(5);
    for(const [i,sample] of run.survey.history.entries())
        assert.equal(sample.d,predicted.values[2][i]);
    assert.equal(run.survey.history.length,101); // Both t=0 and t=5 are sampled.
    run.dispose();
    console.log('PASS: drawn tracks, offsets, endpoint, shuttle, depth, validation and field linkage');
}

// The setup panel previews a single source even in a multi-target survey.
{
    const plan={...MagTwinPlan.defaults(),lat:35.765556,lon:119.951111,airframe:'Q3000',
        length:120,spacing:8,rows:7,bearing:90,altitude:10,speed:6};
    const t=plan.targets[0];
    t.xy=[60,-24];
    Object.assign(t.selection,{kind:'submarine',speed:.12,yaw:90});
    const nodes=new Map();
    let dashed=false,marker=null;
    function node(){
        const context=new Proxy({
            createLinearGradient:()=>({addColorStop(){}}),
            setLineDash(v){if(v.length)dashed=true;},
            arc(x,y,r){if(r===8)marker=[x,y];}
        },{get:(obj,key)=>obj[key]??(()=>{})});
        return {width:800,height:570,getContext:()=>context,appendChild(){},setAttribute(){},setPointerCapture(){},
            getBoundingClientRect:()=>({left:0,top:0,width:800,height:570})};
    }
    const clock=global.performance;
    let now=1000;
    global.performance={now:()=>now};
    global.document={createElement:node};
    function el(id){
        if(!nodes.has(id))nodes.set(id,node());
        return nodes.get(id);
    }
    const editor=MagTwinPlan.editor(T,el,()=>true,()=>{});
    const chart=el('simChart'),curve=el('simWaveCurve'),out=el('simWaveValue');
    function settle(){
        for(let i=0;i<32;i++)editor.tick(now+=16);
    }
    const peak=v=>v.reduce((a,b)=>Math.abs(a)>Math.abs(b)?a:b);
    editor.open(plan);settle();
    const before=preview(plan,t);
    assert.equal(before.values[0].length,3052);
    for(const [channel,id] of ['simWaveA','simWaveB','simWaveD'].entries()){
        el(id).onclick();
        assert.equal(Number.parseFloat(out.textContent),+peak(before.values[channel]).toFixed(2));
    }
    el('simWaveB').onclick();
    const initial=out.textContent;
    const down={pointerId:1,button:0,clientX:400,clientY:285};
    chart.onpointerdown(down);
    const scale=650/128;
    chart.onpointermove({...down,clientX:400+34*scale,clientY:285+16*scale});
    editor.tick(now+=40);
    assert.match(out.textContent,/^≈/);
    chart.onpointerup(down);settle();
    t.xy=[94,-40];
    const after=preview(plan,t);
    assert(dashed && out.textContent!==initial);
    assert.equal(Number.parseFloat(out.textContent),+peak(after.values[1]).toFixed(2));
    dashed=false;
    editor.tick(now+=1900);
    assert(!dashed);
    curve.onpointermove({clientX:400});
    const sample=MagTwinMarine.sampler(T,plan,MagTwinPlan.route(plan)).read(1526);
    assert.equal(Number.parseFloat(out.textContent),+sample.bResidual.toFixed(2));
    assert(Math.abs(marker[0]-(400+(sample.lon-60)*scale))<1e-6);
    assert(Math.abs(marker[1]-(285-(sample.lat+24)*scale))<1e-6);
    marker=null;curve.onpointerleave();
    assert.equal(marker,null);
    editor.close();settle();
    assert(el('simWave').hidden && !out.textContent);
    global.performance=clock;
    delete global.document;
    console.log('PASS: target drag comparison, channel peaks, preview refinement, linked cursor and cleanup');
}
