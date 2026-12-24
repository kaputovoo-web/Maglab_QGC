// node tests/field.cjs — independent checkpoints from ppigrf 2.1.0 / IGRF14.shc.
'use strict';
const assert=require('node:assert/strict');
global.window=global;
require('../MagTwinField.js');
const {model,dipole,moment,sourcePosition,create}=global.MagTwinField;
function near(actual,expected,tol=1e-8){
    assert.equal(actual.length,expected.length);
    expected.forEach((v,i)=>assert(Math.abs(v-actual[i])<tol,actual[i]+' vs '+v));
}
for(const [lat,lon,alt,date,n,e,d] of [
    [35.765556,119.951111,18,'2026-12-24',30479.20332292608,-3968.0899501530093,42051.00448148645],
    [0,0,0,'2025-01-01',27456.62176276022,-1926.5485828654773,-15997.352904363132],
    [-60,175,100,'2027-07-03',8175.873651701212,9578.12775024725,-61189.21171647062],
    [84,-123,1000,'2030-01-01',1453.0117074138698,-700.6805278796801,56930.56846774215],
    [35.800117,120.399734,18,'2026-12-24',30455.018243148217,-4020.871233672523,41970.09061193013]
])near(model(Date.parse(date)).field(lat,lon,alt),[n,e,d],.001);
assert.equal(model(0).epoch,Date.UTC(2025,0,1));
assert.equal(model(Date.UTC(2040,0,1)).epoch,Date.UTC(2030,0,1));
console.log('PASS: IGRF-14 vs ppigrf, five geodetic locations, NED, epoch clamp');
near(dipole([1,0,0],1,0,0),[200,0,0]);
near(dipole([0,1,0],2,0,0),[0,-12.5,0]);
near(dipole([0,0,-4],0,0,-2),[0,0,-100]);
near(moment({momentNED:[-10,4,3],chi:.02,volume:2},[0,0,40000]),[-10,4,3+4/Math.PI]);
near(moment({momentNED:null,chi:-.2,volume:.1},[40000,0,0]),[-2/Math.PI,0,0]);
console.log('PASS: axial, transverse and inverse cube dipoles, signed remanence, positive and negative induced moments');
const physics=create(p=>({lat:35+p.y/111000,lon:120+p.x/92000}),Date.UTC(2026,11,24));
const probes=[{x:-.57,y:0,z:17.7},{x:.57,y:0,z:17.7}];
const one={xy:[0,0],selection:{kind:'',momentNED:[100,0,700],depth:8,chi:0,volume:1,speed:0}};
const two={xy:[-5,0],selection:{kind:'ship',momentNED:[0,1200,300],depth:1,chi:.6,volume:20,speed:2,yaw:90}};
const run=(sources,t=0)=>physics.sample(probes,sources,t);
const base=run([]),a=run([one]),b=run([two]),both=run([one,two]);
near(base.axes,probes.flatMap(p=>physics.background(p)));
near([base.aResidual,base.bResidual],[0,0]);
near([both.aResidual,both.bResidual],[both.a-base.a,both.b-base.b]);
near(both.axes,a.axes.map((v,i)=>v+b.axes[i]-base.axes[i]));
near(both.axes,run([two,one]).axes);
near([both.a,both.b],[Math.hypot(...both.axes.slice(0,3)),Math.hypot(...both.axes.slice(3))]);
assert.notEqual(both.a-both.b,base.a-base.b);
near([sourcePosition(two,3).x,sourcePosition(two,3).y],[1,0]);
assert.notEqual(run([two],3).a,b.a);
near(run([]).axes,base.axes);
console.log('PASS: background only, superposition before total-field magnitude, moving vessel and two distinct probes');
