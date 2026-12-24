// node tests/signal.cjs — synthetic observations, no WebGL or flight connection.
'use strict';
const assert=require('node:assert/strict');
global.window=global;
require('../MagTwinSignal.js');
const detector=MagTwinSignal.detector();
const o={obfScale:10,obfMin:2};
function line(shape){
    return Array.from({length:250},(_,seq)=>{
        const x=seq*.5+.11*Math.sin(.13*seq),u=(x-60)/10;
        return {seq,x,y:0,ms:seq*50,d:52000+.1*x+25*shape(u)/(1+u*u)**2.5,ax:120+.25*x};
    });
}
for(const shape of [()=>1,u=>u,u=>2-u*u]){
    const s={history:[],options:{channel:'d'}};
    for(const p of line(shape)){
        s.history.push(p);
        detector.update(s,o);
    }
    const peaks=detector.update(s,o);
    assert.equal(peaks.length,1);
    assert.equal(peaks[0].number,1);
    assert(peaks[0].score>.99 && peaks[0].obf);
    assert(Math.abs(peaks[0].point.x-60)<1);
    assert(s.history.includes(peaks[0].point));
    assert.equal(detector.update(s,o).length,1);
    s.options.channel='ax';
    assert.equal(detector.update(s,o).length,0);
}
function count(history,options=o){
    detector.reset();
    return detector.update({history,options:{channel:'d'}},options).length;
}
const data=line(()=>1);
assert.equal(count(data.slice(0,72)),0);
assert.equal(count(data,{...o,obfMin:20}),0);
assert.equal(count(data.map(p=>({...p,x:0}))),0);
assert.equal(count(data.map(p=>({...p,x:undefined}))),0);
assert.equal(count(data.map(p=>({...p,gap:p.seq%60===0}))),0);
assert.equal(count(data.map(p=>({...p,x:p.x+100*Math.floor(p.seq/60)}))),0);
assert.equal(count(line(()=>0).map(p=>({...p,d:p.d+(p.seq>=120?40:0)}))),0);
assert.equal(count(line(()=>0).map(p=>({...p,d:p.seq===120?51330:p.d}))),0);
assert.equal(count(data.map(p=>({...p,x:10*Math.sin(p.x/10),y:10*Math.cos(p.x/10)}))),0);
assert.equal(count(data.concat(data.map(p=>({...p,x:p.x+125,d:p.d+12.5,seq:p.seq+250,ms:p.ms+12500})))),2);
console.log('PASS: OBF dipole profiles, distance sampling, drift, spike, turn, gap, stationary, GPS loss, reset and separation');

const elements={},moves=[],ctx=new Proxy({},{get:(t,k)=>t[k]??((...args)=>moves.push([k,...args]))});
const el=id=>elements[id]??={classList:{toggle(){}},setAttribute(){},clientWidth:280,clientHeight:45,getContext:()=>ctx};
const scope=MagTwinSignal.scope(el);
const state={survey:{history:data,latest:data.at(-1),value:p=>p.d,baseline:()=>0,options:{channel:'d'},label:'D'},
    unit:'nT',settings:{signal:true,signalSeconds:15}};
data[121].gap=true;
scope.draw(state);
assert.equal(moves.filter(m=>m[0]==='lineTo').length,6+data.length-2);
const n=moves.length;
scope.draw(state);
assert.equal(moves.length,n);
state.settings.signal=false;
scope.draw(state);
assert(el('signal').hidden);
console.log('PASS: time window, data gaps, held samples and hidden signal');

const peak={point:data[120],number:1,obf:true};
let highlight,opened;
const linked=MagTwinSignal.scope(el,{signalPeaks:()=>[peak],editingKey:()=>null,
    hoverPeak:q=>highlight=q,inspectPeak:q=>opened=q});
Object.assign(state.settings,{signal:true,signalSeconds:100,peaks:true,detector:'obf'});
const waveform=el('waveform');
waveform.style={};
waveform.getBoundingClientRect=()=>({left:0,width:waveform.clientWidth});
const mouse={clientX:1+(waveform.clientWidth-2)*(1+(peak.point.ms-state.survey.latest.ms)/100000)};
for(const small of [false,true,false]){
    state.settings.signalSmall=small;
    linked.draw(state);
    opened=null;
    waveform.onpointermove(mouse);
    waveform.onclick(mouse);
    assert.equal(highlight,small?undefined:peak.point);
    assert.equal(opened,small?null:peak);
}
console.log('PASS: 100 s OBF marker hover, click and paused replay collapse/reopen');
