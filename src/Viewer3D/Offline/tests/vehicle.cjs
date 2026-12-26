// node src/Viewer3D/Offline/tests/vehicle.cjs [MAVLink 1 flight.tlog]
// Run the packaged page with Three.js r142 and a deterministic clock. Only
// the browser surface and draw call are stubbed, so this is not a GPU test.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const T = require('../three.min.js');
const read = name => fs.readFileSync(path.join(__dirname, '..', name), 'utf8');

let renders=0, now = 0, animate, scene, camera;
const events = {};
const surface = {
    addEventListener(name, fn) { events[name] = fn; },
    appendChild() {}, setPointerCapture() {}, releasePointerCapture() {}
};
const elements = new Map(), annotations=[], localImages=[];
const overlayContext = new Proxy({
    clearRect(){annotations.length=0;},
    fillText(text){annotations.push(text);}
},{get:(obj,key)=>obj[key]??(()=>{})});
function change(id,value) {
    const target=element(id);
    if (target.type==='checkbox') target.checked=value;
    else target.value=value;
    target.onchange({target});
}
function element(id) {
    if (!elements.has(id)) {
        const state = new Set(), attributes = new Map([['aria-pressed', 'true']]);
        elements.set(id, {
            set id(key){elements.set(key,this);}, width: 640, height: 104, style:{setProperty(){}}, dataset:{}, click(){this.onclick?.();},
            classList: {add(){},remove(){},
                contains: name => state.has(name),
                toggle(name, value = !state.has(name)) {
                    if (value) state.add(name); else state.delete(name);
                    return value;
                }
            },
            getContext: () => id==='overlay'?overlayContext:new Proxy({
                createLinearGradient:()=>({addColorStop(){}})
            }, {get:(t,k)=>t[k]??(()=>{})}),
            getAttribute: key => attributes.get(key),
            setAttribute: (key, value) => attributes.set(key, value),
            addEventListener(name, fn) { this[name] = fn; },
            appendChild() {}
        });
    }
    return elements.get(id);
}
const modeButtons=Array.from(read('index.html').matchAll(/<button data-mode="([^"]+)"[^>]*>([^<]+)<\/button>/g),
    ([,mode,textContent])=>Object.assign(element('camera-'+mode),{dataset:{mode},textContent}));
const winHost=process.env.MAGLAB_TEST_WINDOWS==='1';
const buffers=[];
class Renderer {
    domElement = surface;
    constructor(options) {
        assert.equal(options.alpha,false);
        assert.equal(options.preserveDrawingBuffer,winHost);
    }
    setDrawingBufferSize(w,h,ratio) {
        assert(w>0 && h>0 && ratio>0);
        buffers.push({w,h,ratio});
    }
    render(s, c) {
        ++renders;
        scene = s;
        camera = c;
        scene.updateMatrixWorld();
        camera.updateMatrixWorld();
    }
    dispose() { this.disposed = true; }
}
const ctx = vm.createContext({
    ImageData: class { constructor(data){this.data=data;} },
    THREE: { ...T, WebGLRenderer: Renderer }, atob, URLSearchParams,
    // Obsolete URL settings must have no influence on geometry or the height datum.
    location: { protocol:'qrc:', search: '?terrainMode=2&heightScale=1.5'+(winHost?'&win=1':'') },
    devicePixelRatio:1, document: { documentElement:element('html'),getElementById: element,
        querySelectorAll: selector => selector==='[data-mode]' ? modeButtons : [], createElement: () => element(Symbol()) },
    Image: class {set src(url){this.url=url;localImages.push(this);}}, URL: class {}, innerWidth: 1200, innerHeight: 800,
    Date: { now: () => now, UTC:Date.UTC }, performance: { now: () => now }, requestAnimationFrame(fn) { animate = fn; },
    cancelAnimationFrame() {}, addEventListener: surface.addEventListener, removeEventListener() {},
});
element('detectorEnabled').type='checkbox';
element('mcJre').type='checkbox';
element('trackEllipse').type='checkbox';
element('trackCompare').type='checkbox';
element('trackReadout').type='checkbox';
ctx.window = ctx;
for (const file of ['MagTwinModels.js', 'QuadPlane3000.js', 'MagTwinUAVData.js', 'MagTwinSceneData.js', 'MagTwinCharts.js', 'MagTwinSurvey.js', 'MagTwinPlan.js', 'MagTwinField.js', 'MagTwinMarine.js', 'OceanRenderer.js', 'MagTwinReplay.js', 'SubmarineData.js', 'MagTwinNed.js', 'MagTwinTargets.js', 'MagTwinPreview.js', 'MagTwinReview.js', 'MagTwinHome.js', 'MagTwinSignal.js', 'MagTwinTrack.js', 'MagTwinMap.js', 'MagTwinScene.js']) vm.runInContext(read(file), ctx);
vm.runInContext(read('index.html').split('<script>')[1].split('</script>')[0], ctx);

const api = ctx.maglabOffline;
const v = { id: 1, session: 1, lon: 120, lat: 35.95, alt: 230, relative: 80, heading: 0, pitch: 0, roll: 0,
            connected: true, armed: false, flying: false };
function frame(ms = 50) { now += ms; animate(); }
function send(fields) { api.setTelemetry({ ...v, ...fields }); frame(); }
function close(a, b, tolerance = 1e-6) { assert(Math.abs(a - b) < tolerance, a + ' != ' + b); }
const vector = (x, y, z) => new T.Vector3(x, y, z);
assert.equal(api, ctx.maglabAmap);
{
    const drawer=element('drawer');
    drawer.hidden=true;
    element('layers').click();
    assert(!drawer.hidden);
    for(const active of ['scene','replay','mag']){
        drawer.scrollTop=180;
        element(active+'Tab').click();
        assert.equal(drawer.scrollTop,0);
        for(const name of ['mag','scene','replay']){
            assert.equal(element(name+'Layers').hidden,name!==active);
            assert.equal(element(name+'Tab').getAttribute('aria-pressed'),String(name===active));
        }
    }
    element('close').click();
    assert(drawer.hidden);
    assert.equal(element('layers').getAttribute('aria-expanded'),'false');
    console.log('PASS: layer panel, exclusive tab selection, scrolling and close');
}
{
    let hud, saved, native;
    const originalConsole=vm.runInContext('console',ctx);
    ctx.console={log(msg){
        if(msg.startsWith('MAGTWIN_HUD:'))hud=JSON.parse(msg.slice(12));
        if(msg.startsWith('MAGTWIN_DISPLAY:'))native=msg.substring('MAGTWIN_DISPLAY:'.length);
    }};
    ctx.localStorage={setItem(key,value){if(key==='maglab.twin.display.v3')saved=JSON.parse(value);}};
    const panel=element('modePanel'), toggle=element('modeToggle');
    element('stage').getBoundingClientRect=()=>({left:0,top:0});
    panel.getBoundingClientRect=()=>({left:78,top:180,right:310,bottom:302});
    frame();
    assert(hud.attitudeVisible && hud.flightTapesVisible && panel.hidden);
    assert.equal(element('currentCamera').textContent,'跟飞');
    change('view-flightTapes',false);
    frame();
    assert.equal(hud.flightTapesVisible,false);
    assert(hud.attitudeVisible && !saved.flightTapes);
    change('view-attitude',false);
    frame();
    assert.equal(hud.attitudeVisible,false);
    assert.equal(saved.attitude,false);
    toggle.click();
    frame();
    assert.equal(toggle.getAttribute('aria-expanded'),'true');
    assert.equal(hud.modeBounds.right,310);
    element('camera-top').click();
    frame();
    assert.equal(hud.modeBounds,undefined);
    assert.equal(element('currentCamera').textContent,'俯视');
    assert.equal(element('camera-top').getAttribute('aria-pressed'),'true');
    assert.equal(hud.attitudeVisible,false);
    assert.equal(hud.flightTapesVisible,false);
    change('view-flightTapes',true);
    frame();
    assert(hud.flightTapesVisible && saved.flightTapes && !hud.attitudeVisible);
    toggle.click();
    element('layers').click();
    assert(panel.hidden && !element('drawer').hidden);
    toggle.click();
    assert(!panel.hidden && element('drawer').hidden);
    events.keydown({key:'Escape'});
    assert(panel.hidden);
    api.setCameraMode('follow');
    change('view-attitude',true);
    frame();
    assert(hud.attitudeVisible && saved.attitude);
    const before={opacity:element('mapOpacity').value,window:element('window').value,channel:element('channel').value};
    change('view-attitude',false);
    change('mapOpacity',.45);
    change('window',30);
    change('channel','a');
    const copy=native;
    assert.deepEqual(JSON.parse(copy),saved);
    delete ctx.localStorage;
    change('view-attitude',true);
    change('mapOpacity',.85);
    change('window',10);
    change('channel','d');
    api.restoreDisplay(copy);
    frame();
    assert(!hud.attitudeVisible && hud.flightTapesVisible);
    assert.equal(Number(element('mapOpacity').value),.45);
    assert.equal(Number(element('window').value),30);
    assert.equal(element('channel').value,'a');
    api.restoreDisplay('{broken');
    api.restoreDisplay(JSON.stringify({attitude:'false',survey:{opacity:40},channels:{scalar:'bad'}}));
    assert.equal(Number(element('mapOpacity').value),.45);
    assert.equal(element('channel').value,'a');
    change('view-attitude',true);
    change('mapOpacity',before.opacity);
    change('window',before.window);
    change('channel',before.channel);
    ctx.console=originalConsole;
    console.log('PASS: Qt display roundtrip without web storage, validation and selected channel');
    console.log('PASS: independent attitude and paired flight tapes, persisted preferences, HUD bounds, view selection and exclusive panels');
    const offline=read('../Viewer3DQml/Models3D/OfflineView.qml');
    assert(!offline.includes('onFollowVehicleChanged:'));
    assert(read('../Viewer3DQml/Models3D/Viewer3DModel.qml').includes('_terrainMapView._setFollowVehicle(enabled)'));
    const feedback=[];
    ctx.console={log:s=>{if(s.startsWith('MAGLAB_FOLLOW:'))feedback.push(s);}};
    api.setCameraMode('free');api.setCameraMode('follow');api.setCameraMode('free');
    for(let i=0;i<15;++i)frame(80);
    assert.deepEqual(feedback,['MAGLAB_FOLLOW:false','MAGLAB_FOLLOW:true','MAGLAB_FOLLOW:false']);
    assert.equal(element('currentCamera').textContent,'自由');
    api.setFollowVehicle(true);api.setFollowVehicle(true);frame(80);
    assert.equal(feedback.length,4);
    assert.equal(element('currentCamera').textContent,'跟飞');
    ctx.console=originalConsole;
    console.log('PASS: rapid camera toggles, no QML acknowledgement echo, tracking remains stable');
}
assert.doesNotMatch(read('index.html'),/terrain\.js|maglabTerrain|sentinel\.jpg|qd01\.jpg/);
api.setActive(false);
const paused=renders;
frame(1000);
assert.equal(renders,paused);
api.setActive(true);
api.setActive(true);
frame();
assert.equal(renders,paused+1);
{
    assert.equal(buffers.length,1); // No reallocation on resume.
    const previous=renders;
    ctx.innerWidth=0;
    events.resize();frame();
    assert.equal(renders,previous);
    ctx.innerWidth=3200;
    events.resize();
    ctx.innerWidth=3840;ctx.innerHeight=2160;ctx.devicePixelRatio=2;
    events.resize();events.resize();
    assert.equal(buffers.length,1);
    frame();
    assert.equal(buffers.length,2);
    close(buffers.at(-1).ratio,winHost?2/3:1.5);
    events.resize();frame();
    assert.equal(buffers.length,2);
    let recover=false;
    events.webglcontextlost({preventDefault(){recover=true;}});
    frame();
    assert(recover);
    assert.equal(renders,previous+2);
    events.webglcontextrestored();
    frame();
    assert.equal(renders,previous+3);
    assert.equal(buffers.length,3);
    ctx.innerWidth=1200;ctx.innerHeight=800;ctx.devicePixelRatio=1;
    events.resize();frame();
    assert.deepEqual(buffers.at(-1),{w:1200,h:800,ratio:1});
    const start=renders;
    for(let tick=0;tick<144;tick++)frame(1000/144);
    assert(Math.abs(renders-start-(winHost?60:144))<=1);
    assert.equal(buffers.length,4);
    console.log('PASS: resize bursts, high DPI, 144 Hz pacing, hidden/resumed views and WebGL recovery');
}
assert.equal(api.setDroneModel('https://invalid.example/model'), false);
send({ id: null });
assert(!scene.getObjectByName('UAV_Upright'));
const sample = (seq, fields) => ({ seq, ms: now, lon: 120, lat: 35.95, alt: 99, vector: false,
    a: 50500, b: 50000, fix: 3, ...fields });
{
    const survey=ctx.MagTwinSurvey.create(T,new T.Group(),vector,()=>0,true);
    const [,line]=survey.root.children;
    for(let i=0;i<3;i++) {
        survey.append([sample(i,{lon:12+i,lat:14,alt:0,ms:i*50,a:50000+[0,8,1][i]})]);
        survey.tick(i*50);
    }
    // The profile updates at input cadence without waiting for a map rebuild.
    assert.equal(line.geometry.drawRange.count,12);
    const positions=line.geometry.attributes.position;
    for(let i=0;i<12;i++)assert(positions.getZ(i)>=1.59 && positions.getZ(i)<=5.11);
    assert.deepEqual(Array.from(survey.history,p=>p.d),[0,8,1]);
    survey.append([sample(6,{lon:16,lat:14,alt:0,ms:150})]);
    survey.tick(150);
    assert.equal(line.geometry.drawRange.count,12);
    const saved=survey.snapshot();
    assert(saved && saved.children.length);
    const texture=saved.children[0].material.map;
    assert.notEqual(texture.image.data,survey.root.children[0].children[0].material.map.image.data);
    survey.reset();
    assert.equal(survey.stats.mapped,0);
    assert(texture.image.data.some(x=>x>0));
    assert.equal(survey.snapshot(),null);
    survey.dispose();
    console.log('PASS: 20 Hz monotone profile, no gap interpolation, raw knots and isolated reference map');
}
{
    const parent = new T.Group();
    const survey = ctx.MagTwinSurvey.create(T, parent, vector, () => 0, true);
    const [tiles, line] = survey.root.children;
    survey.append([sample(1, { lon: 24, lat: 24 }), sample(1), sample(2, { b: null })]);
    survey.tick(now);
    assert.equal(survey.stats.rejected, 2);
    assert.equal(survey.baseline(), 500);
    const texture = tiles.children[0].material.map;
    assert.equal(texture.image.data[3], 0); // Outside the interpolation footprint
    assert(texture.image.data[(24 * 128 + 24) * 4 + 3] > 0);
    let removed = 0;
    texture.addEventListener('dispose', () => ++removed);
    for (let i = 3; i <= 22; ++i) survey.append([sample(i, { lon: i * 128 + 24, lat: 24 })]);
    survey.tick(now + 250);
    assert.equal(survey.stats.skipped, 1);
    assert.equal(line.geometry.drawRange.count, 0);
    assert.equal(removed, 1);
    assert.equal(tiles.children.length, 16);
    survey.append([sample(23, { alt: 110 })]);
    assert.equal(tiles.children.length, 16);
    survey.append(Array.from({ length: 17000 }, (_, i) => sample(i + 24, { fix: 0 })));
    assert.equal(survey.history.length, 16384);
    survey.tick(now + 31000);
    assert.equal(survey.start, survey.history.length);
    survey.dispose();
    assert.equal(parent.children.length, 0);
    console.log('PASS: bounded survey history, tile eviction, altitude changes, missing data and expiry');
}
{
    // Exact affine field on staggered parallel lines, with a 40 m gap across
    // a tile seam. No readings are present inside the gap.
    const s=ctx.MagTwinSurvey.create(T,new T.Group(),vector,()=>-6,true);
    s.configure({zero:false,channel:'a',contours:true,interval:5});
    let seq=0;
    const add=(x,y,override={})=>s.append([sample(++seq,{lon:x,lat:y,a:x+2*y,ms:seq*100,...override})]);
    for(let x=100;x<=160;x+=5)add(x,100);
    s.tick(1000);
    assert(Number.isNaN(s.gridAt(130,120)));
    ++seq;
    for(let x=160;x>=132;x-=4)add(x,140);
    s.tick(2400);
    close(s.gridAt(142,120),142+2*120);
    assert(Number.isNaN(s.gridAt(110,120)));
    for(let x=128;x>=100;x-=4)add(x,140);
    s.tick(3500);
    for(let y=101;y<139;y++)for(let x=100;x<160;x++)close(s.gridAt(x,y),x+2*y);
    assert.equal(s.history.length,29);
    assert(s.root.children.at(-1).children.some(l=>l.geometry.drawRange.count>0));
    const middle=s.root.children[0].children.find(t=>t.visible);
    assert.equal(middle.material.map.image.width,200);
    assert(middle.material.map.image.data[(100*200+100)*4+3]>0);
    assert.equal(s.tick(3500),false);
    close(s.mid-s.range,300);
    close(s.mid+s.range,440);
    s.configure({fill:false});
    assert(Number.isNaN(s.gridAt(130,120)));
    s.configure({fill:true});
    assert.equal(s.tick(3500),true);
    close(s.gridAt(130,120),370);
    s.configure({channel:'b'});
    assert.equal(s.tick(3500),true);
    close(s.gridAt(130,120),s.latest.b);
    s.configure({channel:'a'});
    add(130,120,{alt:128});
    s.tick(3800);
    close(s.gridAt(134,121),376);
    s.reset();
    for(let i=0;i<=30;i+=3)add(i,i);
    ++seq;
    for(let i=0;i<=30;i+=3)add(i-18,i+18);
    s.tick(4500);
    close(s.gridAt(6,24),54);
    s.reset();
    for(let i=0;i<=40;i+=4)add(0,i);
    ++seq;
    for(let i=0;i<=40;i+=4)add(32,i,i===20?{fix:0}:{});
    s.tick(5000);
    close(s.gridAt(16,20),56);
    close(s.gridAt(16,26),68);
    s.reset();
    for(const x of [0,2500])for(const y of [0,500])add(x,y);
    for(const interpolation of ['tri','linear','cubic','rbf','nearest']){
        s.configure({interpolation,gridSize:65,levels:32});
        s.tick(5500);
        if(interpolation!=='nearest')close(s.gridAt(1250,250),1750);
        close(s.gridAt(2500,500),3500);
        assert(Number.isNaN(s.gridAt(2600,500)));
        close(s.mid-s.range,0);
        close(s.mid+s.range,3500);
    }
    add(1250,250,{a:60000,recorded:false});
    s.tick(6000);
    close(s.mid+s.range,3500);
    assert.equal(s.stats.mapped,4);
    assert.equal(s.latest.a,60000);
    s.dispose();
    console.log('PASS: 2280 cells, contours, 2.5 km gap, 5 interpolation modes, dynamic scale and stop');

}
{
    const s=ctx.MagTwinSurvey.create(T,new T.Group(),vector,()=>-6,true);
    const axes=[3,4,0,0,0,-2];
    const vec={vector:true,axes,a:5,b:2,roll:0,pitch:0,yaw:0};
    s.append([sample(1,vec),sample(2,{...vec,axes:[3,null,0,0,0,-2]})]);
    assert.equal(s.history.length,1);
    assert.equal(s.stats.rejected,1);
    assert.equal(Object.keys(s.channels).length,12);
    for(const [channel,expected] of Object.entries({a:5,b:2,d:3,ax:3,ay:4,az:0,bx:0,by:0,bz:-2,dx:3,dy:4,dz:2})){
        s.configure({channel,zero:false});
        close(s.value(s.latest),expected);
        close(s.latest.x,120+({a:-.57,b:.57,d:0})[channel[0]]);
    }
    const noMounts=ctx.MagTwinSurvey.create(T,new T.Group(),vector,()=>-6,false,()=>false);
    noMounts.append([sample(1,vec)]);
    noMounts.configure({channel:'ax'});
    close(noMounts.latest.x,120);
    close(noMounts.latest.z,99);
    noMounts.dispose();
    s.configure({channel:'ay',zero:true});
    s.pin();
    s.append([sample(3,{...vec,axes:[3,8,0,0,0,-2],a:Math.sqrt(73)})]);
    close(s.value(s.latest),4);
    s.append([sample(4)]);
    assert.equal(s.history.length,1);
    assert.equal(s.options.channel,'d');
    assert.equal(Object.keys(s.channels).length,3);
    close(s.baseline(),500);
    s.dispose();
    const header=['时间','经度','纬度','高度','定位','高度','磁通门1_X(nT)',...Array(16).fill('v')].join(',');
    const row=[120000,120,35,20,6,0,...axes,...Array(9).fill(0),1,'crc'].join(',');
    const record=ctx.MagTwinReplay.parse(header+'\n'+row);
    close(record.frames[0].a,5);close(record.frames[0].b,2);
    assert.deepEqual(Array.from(record.frames[0].axes),axes);
    api.resetSurvey(0,true);
    frame(250);
    assert.equal(element('channelMode').textContent,'矢量 · 原始轴');
    api.appendSamples(0,[sample(1,vec)]);
    frame(250);
    change('channel','bz');
    change('survey-zero',false);
    frame(250);
    assert.equal(element('value').textContent,'-2.00');
    assert(element('vectorReading').textContent.includes('-2.0'));
    change('survey-zero',true);
    console.log('PASS: twelve vector channels, source switch, lever arm, pinned baseline, bad axis and vector CSV');
}
{
    const style={interpolation:'linear',gridSize:100,levels:16};
    api.setSurveySettings(style,false,false,'');
    assert(element('capture').disabled);
    api.setSurveySettings(style,false,true,'');
    assert(!element('capture').disabled);
    api.setSurveySettings(style,true,true,'');
    assert.equal(element('capture').getAttribute('aria-pressed'),'true');
    assert.equal(element('gradient').style.background.match(/rgb\(/g).length,16);
    api.setSurveySettings(style,false,true,'');
    assert.equal(element('capture').getAttribute('aria-pressed'),'false');
    change('survey-zero',true);
    api.setDetection({available:true,busy:false,count:2});
    assert(!element('detectRun').hidden);
    api.setSurveySettings(style,true,true,'');
    assert(element('detectRun').hidden);
    api.setSurveySettings(style,false,true,'');
    api.setDetection({available:false});
    api.resetSurvey(0,false,true);
    const prior=scene.getObjectByName('PriorSurvey');
    assert(prior);
    let freed=0;
    prior.children[0].material.map.addEventListener('dispose',()=>++freed);
    api.resetSurvey(0,false,false);
    assert.equal(freed,1);
    assert(!scene.getObjectByName('PriorSurvey'));
    console.log('PASS: detector availability, previous layer replacement and GPU disposal');
}
api.resetSurvey(1,false);
frame(250);
assert.equal(element('channelMode').textContent,'标量通道');
api.appendSamples(0, [sample(1)]);
frame(250);
assert.equal(element('value').textContent, '等待采样');
api.appendSamples(1, [sample(1), sample(2, { a: 50512, lon: 120.00001 })]);
frame(250);
assert.equal(element('value').textContent, '+12.00');
const receiver = scene.getObjectByName('ReceiverSurvey');
const [heat, trace, curtain] = receiver.children;
assert.equal(heat.children.length, 4);
const ocean = scene.getObjectByName('OceanReference');
const water = ocean.children[1], bed = ocean.children[2];
close(water.position.z, 0);
assert(bed.position.z <= -100);
for (const tile of heat.children) {
    close(tile.position.z, .08);
    assert(tile.renderOrder > water.renderOrder);
}
close(scene.fog.density, 0);
console.log('PASS: heatmap above mean sea level, deep floor and clear aerial view');
assert.equal(trace.geometry.drawRange.count, 2);
assert.equal(curtain.geometry.drawRange.count, 6);
close(trace.geometry.attributes.position.getZ(0), 100.6,1e-5);
api.setCameraMode('overview');
frame(560);
assert(annotations.includes('#01'));
assert(!annotations.some(t=>t.includes('待判读')));
change('detectorEnabled',false);
frame(100);
assert(!annotations.includes('#01'));
assert(element('detectorMethod').hidden && element('thresholdOptions').hidden && element('obfOptions').hidden);
change('detectorEnabled',true);
change('detector','obf');
frame(90);
assert(element('thresholdOptions').hidden && !element('obfOptions').hidden);
change('detectorEnabled',false);
assert(element('obfOptions').hidden);
change('detectorEnabled',true);
assert(!element('obfOptions').hidden);
console.log('PASS: anomaly master switch keeps detector selection');
assert(!annotations.includes('#01')); // Too short for OBF. Never fall back to a threshold.
assert(!element('signal').hidden);
element('signalToggle').click();
frame(90);
assert(element('signal').classList.contains('small'));
element('signalToggle').click();
element('signalSeconds').click();
frame(90);
assert.equal(element('signalSeconds').textContent,'30 s');
change('view-signal',false);
frame(90);
assert(element('signal').hidden);
change('view-signal',true);
change('detector','threshold');
frame(90);
assert(!element('thresholdOptions').hidden && element('obfOptions').hidden);
assert(annotations.includes('#01'));
console.log('PASS: OBF and threshold selection, independent signal scope, collapse and time span');
change('view-peaks',false);
frame(90);
assert(!annotations.includes('#01'));
pickPoint(vector(.90,0,.12).project(camera));
assert.notEqual(element('review').hidden,false);
change('view-peaks',true);
frame(90);
assert(annotations.includes('#01'));
pickPoint(vector(.90,0,.12).project(camera));
assert.equal(element('review').hidden,false);
assert.match(element('observation').textContent,/PROBE.*12.00/);
submit('cylinder','7.2','31.5');
// The layer checks above also advance the virtual clock. Stay inside the
// 2 s freshness interval until we explicitly exercise a stale stream.
frame(100);
const interpretation=scene.getObjectByName('ManualInterpretations');
close(interpretation.children[0].position.z,-7.2);
change('style','natural');
frame(100);
assert(!interpretation.visible && !receiver.visible);
change('style','clear');
frame(100);
assert(interpretation.visible && receiver.visible);
change('survey-zero',false);
frame(100);
assert.equal(element('value').textContent,'+512.00');
change('survey-zero',true);
change('survey-map',false);
assert(!heat.visible);
change('survey-map',true);
change('survey-profile',false);
assert(!trace.visible && curtain.visible);
change('survey-profile',true);
frame(2500);
assert(element('quality').textContent.includes('断流'));
assert(element('locate').disabled);
api.appendSamples(1, [sample(3)]);
frame(250);
assert.equal(trace.geometry.drawRange.count, 2);
api.appendSamples(1, [sample(4, { fix: 1 })]);
frame(250);
assert(element('locate').disabled);
api.appendSamples(1, [sample(5, { vector: true, axes:[50500,0,0,50000,0,0] })]);
frame(250);
assert.equal(heat.children.length, 4);

assert(element('quality').textContent.includes('同帧定位'));
element('clear').click();
assert.equal(interpretation.children.length,0);
change('sceneMode','demo');
assert(!scene.getObjectByName('Marine_DEMO')); // clearing cannot bypass an active receiver
frame(2100);
change('sceneMode','demo');
frame(250);
assert(!scene.getObjectByName('Coastal_Workboat_DEMO'));
const underwater = scene.getObjectByName('DemoAnomaly');
assert(!scene.getObjectByName('Target_450_R60_DEMO'));
assert(underwater && !receiver.parent.visible);
close(underwater.position.z, .12);
assert.equal(element('source').textContent, 'DEMO');
change('mcJre',true);frame(100);
assert(!element('trackLayers').hidden && !element('trackCompareRow').hidden);
assert(element('trackEllipse').checked && element('trackCompare').checked);
assert(!element('compareLegend').hidden && element('trackErrors').hidden);
{
    const q=ctx.MagTwinField.referenceMotion(underwater.userData.entry,0);
    const point={id:1,ms:0,x:q.x+3,y:q.y+4,vx:q.vx,vy:q.vy};
    const result={epoch:1,id:1,points:[point],covariance:[4,1,1,0,0,0,.01,0,.01]};
    api.trackResult(result);frame(100);
    assert(!element('trackErrors').hidden && element('speedErrorRow').hidden);
    assert.equal(element('positionError').textContent,'5.00 m');
    api.trackResult({...result,id:2,points:[point,{...point,id:2,ms:50,vx:q.vx+.004}]});
    frame(100);
    assert(!element('speedErrorRow').hidden);
    assert.equal(element('speedError').textContent,'<0.01 m/s');
    assert(!element('trackReadoutRow').hidden && element('trackReadout').checked);
    let saved;
    ctx.localStorage={setItem(key,value){if(key==='maglab.twin.display.v3')saved=JSON.parse(value);}};
    change('trackReadout',false);frame(100);
    assert(!saved.trackReadout && saved.trackCompare && saved.trackEllipse);
    assert(element('trackErrors').hidden && element('compareLegend').hidden && !element('datum').hidden);
    change('trackReadout',true);frame(100);
    assert(!element('trackErrors').hidden && !element('compareLegend').hidden);
    // Passing the 50 ms observation interval changes the badge, not the sample clock.
    assert.equal(element('trackStatus').textContent,'预测');
    assert(element('lastEstimate').hidden);
    delete ctx.localStorage;
}
change('trackCompare',false);frame(100);
assert(element('compareLegend').hidden && element('trackReadoutRow').hidden);
change('trackCompare',true);
change('mcJre',false);frame(100);
assert(element('trackLayers').hidden && element('compareLegend').hidden);
{
    const demoAircraft=scene.getObjectByName('Marine_DEMO').getObjectByName('UAV_Upright');
    const start=demoAircraft.position.clone();
    frame(150);
    const travel=demoAircraft.position.clone().sub(start).setZ(0).normalize();
    const nose=vector(0,-1,0).applyQuaternion(demoAircraft.getObjectByName('UAV_Upright_Visual')
        .getWorldQuaternion(new T.Quaternion())).setZ(0).normalize();
    close(travel.dot(nose),1);
}
assert(scene.getObjectByName('DemoSurvey').children[0].children.length);
for (const tile of scene.getObjectByName('DemoSurvey').children[0].children) close(tile.position.z,.08);
api.setCameraMode('target');
frame(550);
close(camera.position.distanceTo(underwater.position), 1.65);
const beforeFree = underwater.position.clone().project(camera);
api.setCameraMode('free');
frame();
close(underwater.position.clone().project(camera).distanceTo(beforeFree), 0);
function pickPoint(point) {
    const e={button:0,clientX:(1+point.x)*ctx.innerWidth/2,clientY:(1-point.y)*ctx.innerHeight/2};
    events.pointerdown(e);events.pointerup(e);
}
function submit(kind,depth,moment) {
    element('kind-'+(kind||'unknown')).click();
    element('estimateDepth').value=depth;
    for(const [i,axis] of ['N','E','D'].entries())
        element('moment'+axis).value=moment===''?'':[moment,'-2','0'][i];
    element('reviewForm').onsubmit({preventDefault(){}});
}
pickPoint(beforeFree);
assert.equal(element('review').hidden,false);
assert.equal(element('kind-unknown').getAttribute('aria-pressed'),'true');
assert.equal(element('momentN').value,0);
submit('original','','15');
assert(!scene.getObjectByName('Target_450_R60_DEMO'));
frame(250);
pickPoint(beforeFree);
assert.equal(element('kind-original').getAttribute('aria-pressed'),'true');
assert.equal(element('estimateDepth').value,'');
element('kind-sphere').click();
frame(200);
assert.equal(element('kind-sphere').getAttribute('aria-pressed'),'true');
assert.equal(element('kind-original').getAttribute('aria-pressed'),'false');
submit('original','4.35','15');
frame(250);
const ref=scene.getObjectByName('Target_450_R60_DEMO');
close(ref.geometry.boundingSphere.radius, 0.225, 0.015);
close(ref.position.z,-4.35);
pickPoint(ref.position.clone().project(camera));
assert.equal(element('momentN').value,15);
assert.equal(element('momentE').value,-2);
assert.equal(element('momentD').value,0);
submit('box','3','');
frame(250);
assert(!ref.parent);
const box=scene.getObjectByName('ManualInterpretations').children[0];
pickPoint(box.position.clone().project(camera));
submit('ship','','');
frame(250);
assert(!box.parent);
const hull=scene.getObjectByName('Interpreted_Workboat');
assert.equal(hull.geometry.index.count,420900);
assert.equal(hull.geometry.index.array.BYTES_PER_ELEMENT,4);
assert(hull.geometry.index.array.some(i=>i>65535));
close(hull.rotation.z,Math.PI/2);
close(hull.position.z,-2.15);
const center=hull.position.clone();center.z+=5;
close(camera.position.distanceTo(center),Math.max(42,46/camera.aspect));
pickPoint(center.project(camera));
assert.equal(element('kind-ship').getAttribute('aria-pressed'),'true');
let hullFreed=0;
hull.geometry.addEventListener('dispose',()=>++hullFreed);
element('estimateYaw').value='90';
submit('submarine','12','9');
frame(250);
const sub=scene.getObjectByName('Interpreted_Submarine');
assert(sub && sub.geometry.index.count>5000);
close(sub.position.z,-12);
close(sub.rotation.z,-Math.PI/2);
close(camera.position.distanceTo(sub.position),Math.max(42,46/camera.aspect));
pickPoint(sub.position.clone().project(camera));
assert.equal(element('kind-submarine').getAttribute('aria-pressed'),'true');
let subFreed=0;
sub.geometry.addEventListener('dispose',()=>++subFreed);
element('undoReview').click();
assert.equal(subFreed,1);
assert(!sub.parent);
assert(!hull.parent);
assert.equal(hullFreed,1);
console.log('PASS: unknown point, depth validation, moment, ship heading, camera framing, replacement and disposal');
// The four exported vessels use local +Y for the bow. Depth is referenced to
// the keel of floating ships or the lowest fragment of the wreck.
{
    const models=[
        ['trawler','Fishing_Trawler',31064,26.06,2.45],
        ['destroyer','Destroyer',23036,148.05,5.67],
        ['container','Container_Ship',77704,228.22,10],
        ['wreck','Shipwreck',21484,67.66,0]
    ];
    for(const [kind,file,faces,length,draft] of models){
        vm.runInContext(read(file+'.js'),ctx);
        api.setCameraMode('target');
        frame(600);
        pickPoint(underwater.position.clone().project(camera));
        assert.equal(element('review').hidden,false);
        const search=element('targetSearch');
        search.value=file.toLowerCase().replace('_',' ');
        search.input();
        assert.equal(element('kind-'+kind).hidden,false);
        assert.equal(element('kind-box').hidden,true);
        if(kind==='wreck'){
            submit(kind,'','');
            frame(200);
            assert.equal(scene.getObjectByName('ManualInterpretations').children.length,0);
            pickPoint(underwater.position.clone().project(camera));
        }
        element('estimateYaw').value='90';
        submit(kind,kind==='wreck'?'40':'','145');
        frame(250);
        const mesh=scene.getObjectByName('Interpreted_'+file);
        assert(mesh);
        const {geometry:g}=mesh;
        assert.equal(g.index.count,faces*3);
        assert.equal(g.index.array.BYTES_PER_ELEMENT,kind==='container'?4:2);
        close(g.boundingBox.getSize(vector()).y,length,.02);
        close(g.boundingBox.min.z+mesh.position.z,kind==='wreck'?-40:-draft,.005);
        close(vector(0,1,0).applyQuaternion(mesh.quaternion).x,1);
        const mid=g.boundingBox.getCenter(vector()).applyMatrix4(mesh.matrixWorld);
        for(let i=0;i<g.attributes.position.count;i++){
            const p=vector().fromBufferAttribute(g.attributes.position,i).applyMatrix4(mesh.matrixWorld).project(camera);
            assert(Math.max(Math.abs(p.x),Math.abs(p.y),Math.abs(p.z))<1,file+' out of frame');
        }
        let freed=0;
        g.addEventListener('dispose',()=>++freed);
        pickPoint(mid.clone().project(camera));
        assert.equal(element('kind-'+kind).getAttribute('aria-pressed'),'true');
        element('kind-sphere').click();
        assert.equal(freed,0);
        if(kind!=='wreck'){
            submit(kind,'15','');
            frame(200);
            const updated=scene.getObjectByName('Interpreted_'+file);
            close(updated.position.z+updated.geometry.boundingBox.min.z,-15);
            assert.equal(updated.geometry,g);
            pickPoint(g.boundingBox.getCenter(vector()).applyMatrix4(updated.matrixWorld).project(camera));
        }
        element('undoReview').click();
        assert.equal(freed,1);
    }
    console.log('PASS: four vessel exports, search, unknown wreck depth, heading, draft, per-vertex camera fit, sharing and undo');
}
change('sceneMode','marine');
assert(!underwater.parent?.parent);
assert(receiver.parent.visible);
assert(!scene.getObjectByName('Marine_DEMO'));
change('sceneMode','demo');
frame();
send();
assert(!scene.getObjectByName('Marine_DEMO'));
assert(element('demo').disabled);
console.log('PASS: batch generations, layers, demo, 32-bit mesh, camera, session separation');
api.setCameraMode('follow');
send();
frame(550);
const model = scene.getObjectByName('UAV_Upright');
const pose = model.parent;
close(pose.position.clone().project(camera).y,-.28);
const visual = model.getObjectByName('UAV_Upright_Visual');
const rotors = visual.children.slice(1);
assert.equal(rotors.length, 4);
for (const part of visual.children) {
    const rgb = part.geometry.attributes.color.array;
    assert(rgb.length > 0);
    for (let i = 0; i < rgb.length; i += 3) {
        assert(rgb[i] >= 11 && rgb[i] <= 24 && rgb[i + 1] === rgb[i] + 3 && rgb[i + 2] === rgb[i] + 7);
    }
}
assert.equal(visual.children.reduce((sum, m) => sum + m.geometry.index.count / 3, 0), 154674);
const fov = pose.children.find(m => m.renderOrder === 18);
assert(fov.visible);
assert.equal(fov.geometry.index.count,12);
assert(!fov.material.depthWrite && fov.material.depthTest);
close(fov.scale.z, 230);
const footprint = fov.getObjectByName('PhotoFootprint');
assert(footprint && footprint.geometry.index.count === 6);
function checkFootprint() {
    assert(fov.visible);
    for (let i=1; i<=4; i++) {
        const p = new T.Vector3().fromBufferAttribute(footprint.geometry.attributes.position, i);
        close(footprint.localToWorld(p).z, 0, 1e-4);
    }
}
checkFootprint();
{
    const count=buffers.length;
    api.setCameraFov({visible:false,horizontal:60,vertical:45,opacity:.35});
    frame();
    assert(!fov.visible);
    api.setCameraFov({visible:true,horizontal:60,vertical:45,opacity:.35});
    frame();
    close(fov.scale.x,230*Math.tan(Math.PI/6));
    close(fov.material.uniforms.alpha.value,.35);
    checkFootprint();
    assert.equal(buffers.length,count);
    api.setCameraFov({visible:true,horizontal:45,vertical:71,opacity:.22});
    frame();
    console.log('PASS: live camera FOV updates retain the scene and footprint');
}
close(pose.position.z, 230);
const pivots = rotors.map(r => r.position.clone());
for (const r of rotors) {
    close(Math.abs(r.position.x), 0.385848);
    close(Math.abs(r.position.y), 0.385848);
    close(r.position.z, 0.08457);
    close(r.rotation.z, 0);
}
send({ armed: true });
const idle = rotors[0].rotation.z;
send({ armed: true, flying: true });
assert(Math.abs(rotors[0].rotation.z - idle) > Math.abs(idle));
rotors.forEach((r, i) => {
    assert.equal(Math.sign(r.rotation.z), i % 2 ? 1 : -1);
    close(r.position.distanceTo(pivots[i]), 0);
});
const stop = rotors[0].rotation.z;
send({ flying: true });
close(rotors[0].rotation.z, stop);
send({ connected: false, armed: true });
assert(!pose.visible);
close(rotors[0].rotation.z, stop);
for (const [heading, x, y] of [[0,0,1], [90,1,0], [180,0,-1], [270,-1,0]]) {
    send({ relative: null, alt: null });
    assert(!pose.visible);
    send({ heading });
    // Use the actual exported nose axis so a reversed mesh cannot pass by
    // checking only the vehicle telemetry frame.
    const nose = vector(0, -1, 0).applyQuaternion(visual.getWorldQuaternion(new T.Quaternion()));
    close(nose.distanceTo(vector(0,1,0).applyQuaternion(pose.quaternion)),0);
    for(const rotor of rotors){
        const [px,py,pz]=ctx.MagTwinUAVData[rotor.name].pivot;
        const hub=pose.localToWorld(vector(-px,-py,pz));
        close(hub.distanceTo(rotor.getWorldPosition(vector())),0);
    }
    close(nose.distanceTo(vector(x, y, 0)), 0);
    close(camera.getWorldDirection(vector()).setZ(0).normalize().dot(nose), 1);
}
// Live telemetry, flying south while the nose points north. The camera must
// remain aft and hold its angle above the tail regardless of the ground track.
for (const [heading,pitch,roll] of [[9,-14,19],[359,7,-18],[1,-10,0]]) {
    send({heading:NaN});
    send({source:'LIVE',heading,pitch,roll,flying:true,armed:true,speed:10,course:189,
          alt:16,relative:11.4,lat:35.760246,lon:119.945739});
    const nose=vector(0,-1,0).applyQuaternion(visual.getWorldQuaternion(new T.Quaternion()));
    const rear=camera.position.clone().sub(model.getWorldPosition(vector())).normalize();
    close(rear.dot(nose),-Math.cos(28*Math.PI/180));
    assert(rear.z>0);
    close(rear.setZ(0).normalize().dot(nose.setZ(0).normalize()),-1);
}
api.setCameraMode('side');
frame(550);
api.setCameraMode('free');
api.setCameraMode('follow');
for(let i=1;i<=12;i++){
    send({source:'LIVE',heading:1,alt:16,relative:11.4,pitch:-10,roll:0,flying:true,armed:true,
          lat:35.760246-i*.000004,lon:119.945739+i*.000002});
    const rear=camera.position.clone().sub(model.getWorldPosition(vector())).normalize();
    const nose=vector(0,-1,0).applyQuaternion(visual.getWorldQuaternion(new T.Quaternion()));
    close(rear.dot(nose),-Math.cos(28*Math.PI/180));
    assert(rear.z>0);
}
send({heading:NaN});
send({source:'SITL',heading:9,pitch:-14,roll:19,armed:true,flying:true});
close(camera.getWorldDirection(vector()).z,-Math.sin(20*Math.PI/180));
console.log('PASS: live aft camera, pitch, bank, cross-track heading and unchanged SITL elevation');
send({ heading: NaN });
send({ pitch: 20, roll: 15, lon: 120.001, lat: 35.951 });
assert(vector(0, 1, 0).applyQuaternion(pose.quaternion).z > 0);
assert(vector(1, 0, 0).applyQuaternion(pose.quaternion).z < 0);
close(fov.getWorldQuaternion(new T.Quaternion()).angleTo(pose.quaternion), 0);
close(vector(0,-1,0).applyQuaternion(visual.getWorldQuaternion(new T.Quaternion()))
    .distanceTo(vector(0,1,0).applyQuaternion(pose.quaternion)),0);
checkFootprint();
close(pose.position.x, 90.22, 0.1);
close(pose.position.y, 110.96, 0.1);
send({ lon: null });
send({ heading: 359 });
send({ heading: 1 });
const nose = vector(0, 1, 0).applyQuaternion(pose.quaternion);
assert(nose.y > 0.9998 && nose.x < 0);
frame(100);
assert(vector(0, 1, 0).applyQuaternion(pose.quaternion).x > 0);
api.setCameraMode('top');
frame(550);
assert(camera.getWorldDirection(vector()).z < -0.9999);
assert(vector(0, 1, 0).applyQuaternion(camera.quaternion).y > 0.9999);
{
    const globe=element('ned');
    globe.getBoundingClientRect=()=>({width:132,height:132,left:0,top:0});
    globe.setPointerCapture=()=>{};
    const point=(x,y)=>({button:0,pointerId:3,clientX:x,clientY:y,type:'pointerup'});
    const click=(x,y)=>{globe.pointerdown(point(x,y));globe.pointerup(point(x,y));frame();};
    const radius=camera.position.distanceTo(pose.position);
    click(66,22); // top view: X north at the top, orbit to the north side
    close(camera.getWorldDirection(vector()).y,-1);
    click(22,66); // positive Y east is now screen-left
    close(camera.getWorldDirection(vector()).x,-1);
    click(66,110); // positive Z down is at the bottom
    close(camera.getWorldDirection(vector()).z,1);
    globe.pointerdown(point(55,45));
    globe.pointermove(point(71,66));
    globe.pointerup(point(71,66));
    frame();
    assert(camera.getWorldDirection(vector()).z<.99);
    close(camera.position.distanceTo(pose.position),radius);
    globe.keydown({key:'Home',preventDefault(){}});
    frame();
    close(camera.getWorldDirection(vector()).z,-1);
    close(vector(0,1,0).applyQuaternion(camera.quaternion).y,1);
    console.log('PASS: NED X north, Y east, Z down, axis alignment, polar drag and range preservation');
}
events.pointerdown({ clientX: 0, clientY: 0, button: 2 });
const beforePan = camera.position.clone();
events.pointermove({ clientX: 100, clientY: 0 });
assert(camera.position.x < beforePan.x);
events.pointerdown({ clientX: 0, clientY: 0 });
const fixed = camera.position.clone();
send({ lon: 120.0001 });
close(camera.position.distanceTo(fixed), 0);
api.setFollowVehicle(true);
frame(550);
close(camera.position.distanceTo(pose.position),1.205/(.16*1.5*2*Math.tan(Math.PI/6)));
api.setRouteWgs84([{ ...v, seq: 0 }, { ...v, lat: 35.952, seq: 1 }]);
send();
const tube = () => scene.getObjectByProperty('renderOrder', 19);
const route = tube();
assert(route);
for (let i = 0; i < 50; ++i) send({ heading: i, pitch: i / 2 });
assert.equal(tube(), route);
assert.equal(scene.getObjectByName('UAV_Upright'), model);
api.setCameraMode('overview');
frame();
assert(model.visible && tube());
api.setCameraMode('follow');
frame();
assert(model.visible);
let disposed = 0;
for (const mesh of visual.children) mesh.geometry.addEventListener('dispose', () => ++disposed);
visual.children[0].material.addEventListener('dispose', () => ++disposed);
send({ session: 2, id: 2, heading: 180 });
assert.equal(disposed, 6);
assert.equal(model.parent, null);
frame(1600);
assert(!pose.visible);
api.setRouteWgs84([]);
assert(!tube());
send({session:4,relative:0,flying:false});
assert(!fov.visible);
send({session:5,pitch:85});
assert(!fov.visible);
send({session:6,roll:10,pitch:-12});
checkFootprint();
for(const [i,lon,lat] of [[1,-74,40.71],[2,126.63,45.75],[3,179.99995,-33],[4,5,89.99]]){
    const fix={session:i+10,lon,lat,alt:180,relative:30,home:[lon,lat,150]};
    send(fix);
    close(pose.position.z,180);
    close(pose.position.x,0);
    close(pose.position.y,0);
    close(fov.scale.z,180);
    if(i===3){
        send({...fix,lon:-179.99995});
        frame(500);
        assert(pose.position.x>0 && pose.position.x<10);
    }
    api.setRouteWgs84([{seq:0,lon,lat,alt:150},{seq:1,lon,lat:lat+.001,frame:1,rawAlt:30,alt:180}]);
    const path=tube().geometry.parameters.path.points;
    close(path[0].z,150);
    close(path.at(-1).z,180);
    api.setRouteWgs84([]);
}
console.log('PASS: sea-only, four WGS84 origins, dateline, AMSL, relative route and probe interpretation');
{
    const pad=scene.getObjectByName('HYH_LaunchPad');
    const ground={session:85,relative:0,alt:11.5,flying:false,home:[v.lon,v.lat,11]};
    api.setCameraMode('follow');
    send(ground);
    frame(550);
    const uav=scene.getObjectByName('UAV_Upright');
    const deck=scene.getObjectByName('HYH_Deck');
    assert(pad.visible && deck.material.map.isCanvasTexture);
    const paint=deck.material.map;
    assert.deepEqual(localImages.map(img=>img.url),['/maglab/heu.svg','HYH.webp']);
    const version=paint.version;
    // The two local badges can finish loading in either order.
    localImages[1].onload();
    localImages[0].onload();
    assert.equal(paint.version,version+2);
    close(pad.position.z,11.5);
    for(const alt of [11.8,11.4,11.7]){
        send({...ground,alt,armed:true});
        frame(110);
        close(pose.position.z,pad.position.z);
        close(new T.Box3().setFromObject(uav,true).min.z,pad.position.z,.002);
        close(water.position.z,0);
    }
    change('view-pad',false);frame(80);
    assert(!pad.visible && pose.visible);
    change('view-pad',true);frame(80);
    assert(pad.visible && scene.getObjectByName('HYH_Deck')===deck);
    assert.equal(localImages.length,2);
    const flight={...ground,alt:31.7,relative:20,armed:true,flying:true};
    send(flight);
    for(let i=0;i<10;i++)frame(100);
    close(pad.position.z,11.7);
    close(pose.position.z,31.7,.002);
    assert(fov.visible);
    checkFootprint();
    send({...flight,session:86,home:null});
    assert(!pad.visible);
    send({...flight,session:87,alt:null,relative:20});
    close(pose.position.z,31);
    close(pad.position.z,11);
    send({...ground,session:88,home:null,alt:.03});
    close(pad.position.z,.03);
    assert(water.material.uniforms.launchSite.value.z>0);
    send({...ground,session:89,alt:null,home:null});
    assert(!pose.visible && !pad.visible);
    console.log('PASS: HYH deck, AMSL drift, idle, liftoff, late Home, fallback, sea clipping and session reset');
}
console.log('PASS: geometry, axes, WGS84, SLERP, hubs, arm/link, cameras, route, FOV, switch, expiry, disposal');

// Optional replay of the pymavlink Swift test fixture, in recorded order.
// Use the flight controller's GLOBAL_POSITION_INT and ATTITUDE, never infer
// flying from altitude. Ignore a truncated final packet.
if (process.argv[2]) {
    const log = fs.readFileSync(process.argv[2]);
    const sample = { ...v, session: 3 };
    let positions = 0, attitudes = 0, frames = 0, armedFrames = 0, previous = 0;
    for (let i = 0; i + 16 <= log.length;) {
        const t = Number(log.readBigUInt64BE(i)) / 1000;
        assert.equal(log[i + 8], 0xfe);
        const payload = i + 14;
        i += 16 + log[i + 9];
        if (i > log.length) break;
        if (log[payload - 3] !== 1 || log[payload - 2] !== 1) continue;
        switch (log[payload - 1]) {
        case 0:
            sample.armed = !!(log[payload + 6] & 128);
            continue;
        case 33:
            sample.lat = log.readInt32LE(payload + 4) / 1e7;
            sample.lon = log.readInt32LE(payload + 8) / 1e7;
            sample.alt = log.readInt32LE(payload + 12) / 1000;
            sample.relative = log.readInt32LE(payload + 16) / 1000;
            ++positions;
            break;
        case 30:
            sample.roll = log.readFloatLE(payload + 4) * 180 / Math.PI;
            sample.pitch = log.readFloatLE(payload + 8) * 180 / Math.PI;
            sample.heading = Math.floor((log.readFloatLE(payload + 12) * 180 / Math.PI + 360) % 360);
            ++attitudes;
            break;
        default: continue;
        }
        if (!positions || !attitudes || (!sample.lat && !sample.lon)) continue;
        now += Math.max(t - previous, 0);
        previous = t;
        api.setTelemetry(sample);
        animate();
        assert(pose.visible && pose.matrixWorld.elements.every(Number.isFinite));
        close(pose.quaternion.length(), 1);
        if (sample.armed) ++armedFrames;
        ++frames;
    }
    assert(frames && armedFrames);
    console.log('PASS: MAVLink 1 replay', { positions, attitudes, frames, armedFrames });
}
{
    const timeline = ctx.MagTwinCharts.timeline(T);
    const add = (ms, x, heading) => timeline.add({ ms, session: 7, relative: x,
        position: vector(x, 0, 0), rotation: new T.Quaternion().setFromAxisAngle(vector(0,0,1),heading*Math.PI/180) });
    add(0,0,359); add(100,2,1);
    const middle = timeline.at(50);
    close(middle.position.x,1);
    close(middle.relative,1);
    close(middle.rotation.angleTo(new T.Quaternion()),0);
    add(900,3,0);
    assert.equal(timeline.at(500),null);
    assert.equal(timeline.at(901),null);
    const header = ['时间','经度','纬度','高度','定位','高度','光泵1',...Array(18).fill('v')].join(',');
    const row = (t,i) => [t,120+i*.00001,35.95,18,3,0,50500+i,50000,0,0,0,0,0,90,...Array(11).fill(0)].join(',');
    for(const [title,channel] of [['AMC(nT)','amc'],['ITLACNN(nT)','itl']]){
        const data=ctx.MagTwinReplay.parse(header+','+title+'\n'+row(115959,0)+',17.2');
        const test=ctx.MagTwinSurvey.create(T,new T.Group(),vector,()=>0);
        test.append(data.frames);
        test.configure({channel,zero:false});
        close(test.value(test.latest),17.2);
        test.configure({channel:'d'});
        close(test.value(test.latest),500);
        test.dispose();
    }
    console.log('PASS: AMC / ITL-ACNN replay, switching back to raw difference');
    const record = ctx.MagTwinReplay.parse([header,row(235959.5,0),row(0,1),row(.5,2),'bad'].join('\n'));
    assert.equal(record.skipped,1);
    const root = new T.Group();
    const player = ctx.MagTwinReplay.create(T,root,vector,()=>-6,record,r=>r.removeFromParent());
    assert.equal(player.duration,1000);
    player.step(1);
    assert.equal(player.survey.history.length,3);
    assert.equal(player.survey.stats.clockJumps,0);
    close(player.aircraft.position.z,18);
    close(player.relative,0);
    player.seek(250);
    player.step(0);
    assert.equal(player.time,250);
    assert.equal(player.survey.history.length,1);
    assert.equal(player.survey.latest.d,500);
    assert(player.aircraft.visible);
    const replayVisual=player.aircraft.getObjectByName('UAV_Upright_Visual');
    close(vector(0,-1,0).applyQuaternion(replayVisual.getWorldQuaternion(new T.Quaternion())).x,1);
    console.log('PASS: corrected multirotor nose in demo, replay, four live headings and combined pitch/roll');
    player.dispose();
    assert.equal(root.children.length,0);
    console.log('PASS: host sync, gaps, rollover, malformed rows, reverse seek without future samples');
}
{
    const root = new T.Group();
    const s = ctx.MagTwinSurvey.create(T,root,vector,()=>-6,true);
    const start = performance.now();
    let peak=0;
    for (let i=0;i<9000;i++) {
        s.append([sample(i,{ms:i*200,lon:12+i*.5,lat:52,a:50000+20*Math.sin(i*.1),
            yaw:0,roll:0,pitch:0,vector:false})]);
        s.tick(i*200);
        peak=Math.max(peak,s.tileCount);
    }
    assert.equal(s.history.length,9000);
    assert.equal(s.history.length-s.start,151);
    assert(peak<=16);
    const x=s.latest.x;
    s.configure({channel:'a',contours:true});
    s.tick(1800000);
    close(s.latest.x,x-.57);
    assert(s.root.children.at(-1).children.some(line=>line.geometry.drawRange.count>0));
    s.configure({channel:'b'});
    close(s.latest.x,x+.57);
    console.log('PASS: 1800 s virtual, 5 Hz, 9000 frames, channel lever arms, contours',
        {peakTiles:peak, cpuWallMs:Math.round(performance.now()-start)});
    s.dispose();
}
for (const [width,height] of [[1280,720],[1366,768],[1440,900],[1920,1080],[2048,1330],[2560,1440],[2560,1600],[3840,2160]]) {
    ctx.innerWidth=width;ctx.innerHeight=height;
    events.resize();
    api.setCameraMode('follow');
    send({session:5}); frame(550);
    const point=pose.position.clone().project(camera);
    close(point.x,0); close(point.y,-.28);
    const size=1.205/(2*camera.position.distanceTo(pose.position)*Math.tan(Math.PI/6)*camera.aspect);
    assert(size>.12 && size<.20);
}
send({id:null});
for(let i=0;i<20;i++){
    change('sceneMode','demo');
    api.setCameraMode(['follow','side','top','overview','under','free'][i%6]);frame(550);
    assert(scene.getObjectByName('Marine_DEMO'));
    assert(camera.matrixWorld.elements.every(Number.isFinite));
    change('sceneMode','marine');
    assert(!scene.getObjectByName('Marine_DEMO'));
}
console.log('PASS: 8 viewport projections, 20 demo cycles and six modes');
{
    send({session:3,source:'SITL',lon:120,lat:35.95});
    frame(300);
    assert(element('source').hidden);
    const chart=element('chart');
    chart.setPointerCapture=()=>{};
    chart.getBoundingClientRect=()=>({width:260});
    const down={pointerId:9,button:0,clientX:100,clientY:100,preventDefault(){}};
    chart.pointerdown(down);
    chart.pointermove({...down,clientX:146});
    chart.pointerup(down);
    assert.equal(element('view-centerMap').checked,false);
    element('mapHome').click();
    assert.equal(element('view-centerMap').checked,true);
    const resize=element('resizeChart');
    resize.setPointerCapture=()=>{};
    let size;
    element('mini').style.setProperty=(key,value)=>{if(key==='--chart-width')size=value;};
    resize.pointerdown(down);resize.pointermove({...down,clientX:140});resize.pointerup(down);
    assert.equal(size,'308px');
    api.resetSurvey(100,false);
    api.appendSamples(100,[sample(1,{recorded:true}),sample(2,{recorded:true,a:50516}),
                           sample(3,{recorded:false,a:50800}),sample(4,{recorded:true,lon:120.01,a:50900})]);
    const packet={data:'survey.csv',detections:[{index:1,centerLon:120,centerLat:35.95,confidence:.85,
        firstLon:119.999,firstLat:35.951,secondLon:120.001,secondLat:35.949},
        {index:2,centerLon:null,centerLat:35.95}]};
    const beforeSync=camera.position.clone();
    ctx.visualViewport={scale:1.25,offsetLeft:75,offsetTop:38,removeEventListener(){}};
    api.setEvidence(packet);
    assert.equal(element('stage').style.transform,'translate(75px,38px) scale(0.8)');
    assert.equal(beforeSync.distanceTo(camera.position),0);
    ctx.visualViewport={scale:1,offsetLeft:0,offsetTop:0,removeEventListener(){}};
    events.resize();
    assert.equal(element('stage').style.transform,'');
    delete ctx.visualViewport;
    frame(300);
    assert(element('fusionSummary').textContent.includes('1 个'));
    assert.equal(element('fusionActions').hidden,false);
    api.setCameraMode('overview');frame(550);
    assert(annotations.includes('YOLO #01'));
    change('view-candidateLayer',false);frame(100);
    assert(!annotations.includes('YOLO #01'));
    change('view-candidateLayer',true);frame(100);
    assert.equal(interpretation.children.length,0);
    element('nextCandidate').click();
    assert.match(element('observation').textContent,/YOLO.*#01/);
    assert(!element('observation').textContent.includes('框内峰值'));
    element('reviewClose').click();
    api.setEvidence({...packet,matchesSurvey:true});
    frame(300);
    element('nextCandidate').click();
    assert.match(element('observation').textContent,/框内峰值 #2 /);
    assert.equal(element('kind-unknown').getAttribute('aria-pressed'),'true');
    assert.equal(interpretation.children.length,0);
    submit('cylinder','4.2','16');
    frame(300);
    assert.equal(interpretation.children.length,1);
    api.setEvidence({});
    assert.equal(element('fusionActions').hidden,true);
    assert.equal(element('fusionSummary').textContent,'');
    frame(300);
    assert.equal(interpretation.children.length,0);
    console.log('PASS: source badge, mini pan/resize/reset, YOLO candidate, manual approval and cleanup');
}
{
    api.setCameraMode('follow');
    const plane={session:31,id:42,airframe:'Q3000',heading:90,vtolState:3};
    send(plane);
    frame(550);
    const wing=scene.getObjectByName('Q3000');
    assert(wing && !scene.getObjectByName('UAV_Upright'));
    const dir=vector(0,1,0).applyQuaternion(wing.getWorldQuaternion(new T.Quaternion()));
    close(dir.x,1); close(dir.y,0);
    const size=new T.Box3().setFromObject(wing,true).getSize(vector(0,0,0));
    close(size.y,3,1e-4);
    assert(camera.position.distanceTo(pose.position)>6);
    checkFootprint();
    let meshes=0,released=0,black=0;
    wing.traverse(o=>{
        if(!o.geometry)return;
        ++meshes;
        o.geometry.addEventListener('dispose',()=>++released);
        const {skin,color}=o.geometry.attributes;
        for(let i=0;i<skin.count;i++)if(skin.getX(i)){
            assert(color.normalized && color.array[i*3] < 51 && color.array[i*3+1] < 51 && color.array[i*3+2] < 51);
            ++black;
        }
    });
    assert(black>18000);
    const motors=['FL','FR','RL','RR','P'].map(k=>wing.getObjectByName('Rotor_'+k));
    const angles=()=>motors.map(m=>m.rotation.z);
    const centers=motors.map(m=>m.getWorldPosition(new T.Vector3()));
    for(const [armed,vtolState,moving] of [[false,3,'00000'],[true,3,'11110'],[true,1,'11111'],
            [true,4,'00001'],[true,2,'11111'],[false,4,'00000']]){
        const before=angles();
        send({...plane,armed,flying:armed,vtolState});
        assert.equal(angles().map((x,i)=>Number(x!==before[i])).join(''),moving);
        motors.forEach((m,i)=>close(m.getWorldPosition(new T.Vector3()).distanceTo(centers[i]),0));
    }
    send({...plane,session:33,relative:0,flying:false});
    close(pose.position.z,v.alt);
    const parked=scene.getObjectByName('Q3000');
    close(new T.Box3().setFromObject(parked,true).min.z,scene.getObjectByName("HYH_LaunchPad").position.z,.002);
    send({...plane,session:33,connected:false});
    assert(!pose.visible);
    send({...plane,session:33});
    assert.equal(scene.getObjectByName('Q3000'),parked);
    send({...plane,session:33,airframe:'UAV_Upright'});
    assert(!wing.parent && meshes===released && scene.getObjectByName('UAV_Upright'));
    send({...plane,session:33}); // classification can change after parameter download, within the same session
    assert(scene.getObjectByName('Q3000'));
    send({session:32,id:41});
    assert(scene.getObjectByName('UAV_Upright') && !scene.getObjectByName('Q3000'));
    console.log('PASS: Q3000 carbon skin, 3 m span, five pivots, VTOL states, reconnect and airframe swap');
}
// Exercise the same async file input as the page. A replay token stands in
// for the selection owned by OfflineView's native file dialog.
async function checkPlayback() {
    send({id:null});
    frame(2100);
    const header=['时间','经度','纬度','高度','定位','高度','光泵1',...Array(18).fill('v')].join(',');
    const rows=Array.from({length:41},(_,i)=>[140000+Math.floor(i/20),120+Math.floor(i/4)*.00001,
        35.95,18,3,0,50500+i,50000,0,0,0,0,0,90,...Array(11).fill(0)].join(','));
    const content=[header,...rows].join('\n');
    const record=ctx.MagTwinReplay.parse(content);
    assert.equal(record.hz,20);
    assert.equal(record.frames.length,41);
    record.frames.forEach((p,i)=>close(p.ms,i*50));
    const withReset=ctx.MagTwinReplay.parse([header,rows[24],rows[0],rows[0]].join('\n'),false,25);
    close(withReset.frames[2].ms,80);
    const noClock=ctx.MagTwinReplay.parse([header,rows[0],rows[1].slice(rows[1].indexOf(',')),rows[2]].join('\n'),false,20);
    assert.equal(noClock.frames.length,3);
    assert.equal(noClock.frames[1].sensorTime,null);
    close(noClock.frames[2].ms,100);
    const parent=new T.Group();
    const player=ctx.MagTwinReplay.create(T,parent,vector,()=>0,record,r=>r.removeFromParent());
    player.step(.05);
    close(player.aircraft.position.x,120.0000025,1e-8);
    assert.equal(player.survey.history.length,2);
    player.dispose();
    const log=[];
    const before=ctx.console;
    ctx.console={log:value=>log.push(value),info:value=>log.push(value)};
    const file=element('file');
    element('replayHz').value='20';
    api.stageReplay(8);
    file.files=[{name:'repeated.csv',size:content.length,text:async()=>content}];
    await file.onchange({target:file});
    assert(log.includes('MAGTWIN_REPLAY:8'));
    api.setDetection({token:8,available:true,busy:false,count:-1});
    frame(100);
    assert(element('detectRun').hidden);
    for(let i=0;i<21;i++)frame(100);
    assert.equal(element('elapsed').textContent,'2.0 s · 20 Hz');
    assert(!element('detectRun').hidden);
    element('detectRun').onclick({isTrusted:true});
    assert(log.includes('MAGTWIN_DETECT:8'));
    const entries=[];
    element('yoloList').appendChild=row=>entries.push(row);
    const evidence={data:'repeated.csv',detections:[{index:1,centerLon:120.00004,centerLat:35.95}]};
    api.setEvidence({...evidence,replayToken:7});
    assert.equal(entries.length,0);
    api.setEvidence({...evidence,replayToken:8});
    frame(100);
    assert.match(entries[0].textContent,/#01.*35\.950000.*120\.000040/);
    entries[0].click();
    assert.match(element('observation').textContent,/YOLO.*#01/);
    submit('sphere','3','-7');
    const decision=JSON.parse(log.find(s=>s.startsWith('MAGTWIN_REVIEW:')).slice(15));
    assert.deepEqual(decision.momentNED,[-7,-2,0]);
    element('seek').oninput({target:{value:500}});frame(100);
    assert(element('detectRun').hidden);
    element('stop').click();
    assert(log.includes('MAGTWIN_REPLAY:0'));
    ctx.console=before;
    console.log('PASS: sample clock, repeated GPS, reverse seek, replay file isolation, YOLO coordinates and signed NED review');
    change('sceneMode','demo');
    frame(100);
    element('setupSimulation').click();
    const chart=element('simChart');
    chart.width=800;chart.height=570;
    chart.getBoundingClientRect=()=>({width:800,height:570,left:0,top:0});
    chart.setPointerCapture=()=>{};
    for(let n=0;n<10;n++)frame(100);
    assert(!element('simWave').hidden);
    assert.match(element('simWaveValue').textContent,/nT$/);
    element('sim_custom').click();
    assert(element('simWave').hidden);
    assert(element('simRun').disabled);
    const place=(x,y)=>chart.onpointerdown({button:0,clientX:x,clientY:y,pointerId:5});
    place(320,80);place(615,360);
    element('sim_target').click();
    place(400,285);
    const targetLat=element('sim_lat').value;
    element('simForm').onsubmit({preventDefault(){}});
    frame(100);
    const route=scene.getObjectByName('SimulationRoute');
    assert.equal(route.geometry.attributes.position.count,3);
    assert(element('simulation').hidden);
    element('editSimulation').click();
    element('sim_target').click();
    assert.equal(element('sim_lat').value,targetLat);
    element('sim_rows').click();
    element('simReset').click();
    element('simForm').onsubmit({preventDefault(){}});
    frame(100);
    assert.equal(scene.getObjectByName('SimulationRoute').geometry.attributes.position.count,127);
    const settings=ctx.MagTwinPlan.defaults();
    settings.bearing=0;
    const planned=ctx.MagTwinPlan.route(settings);
    close(planned[1].x,0);close(planned[1].y,48);
    close(planned.at(-1).x,30);close(planned.at(-1).y,0);
    assert.throws(()=>ctx.MagTwinPlan.route({...settings,speed:0}));
    const atStart=ctx.MagTwinMarine.create(T,new T.Group(),()=>{},{surfaceZ:0,waveAt:()=>0},
        {...settings,targets:[{...settings.targets[0],xy:[0,0]}]});
    const reading=atStart.survey.latest;
    assert.equal(reading.axes.length,6);
    assert.equal(atStart.survey.channels.aResidual,'T₁−IGRF');
    assert.equal(atStart.survey.channels.bResidual,'T₂−IGRF');
    assert(reading.aResidual!==0 && reading.bResidual!==0);
    close(reading.a,Math.hypot(...reading.axes.slice(0,3)));
    close(reading.d,reading.a-reading.b);
    assert(Math.abs(reading.d)<100 && reading.a>48000 && reading.a<56000);
    atStart.dispose();
    const planner=ctx.MagTwinPlan;
    const mounts=ctx.MagTwinModels.wingMounts;
    const origin=vector(0,0,10);
    const [nose,tail]=ctx.MagTwinModels.probes(T,origin,new T.Quaternion(),mounts);
    close(nose.y,.624);close(nose.x,0);close(nose.z,9.936);
    close(tail.y,-1.156);close(tail.x,0);close(tail.z,10.349);
    close(nose.distanceTo(tail),Math.hypot(1.780,.413));
    const [east,west]=ctx.MagTwinModels.probes(T,origin,new T.Quaternion().setFromAxisAngle(vector(0,0,1),-Math.PI/2),mounts);
    close(east.x,.624);close(west.x,-1.156);close(east.y,0);close(west.y,0);
    const [left,right]=ctx.MagTwinModels.probes(T,origin,new T.Quaternion());
    close(left.x,-.57);close(right.x,.57);
    const wingRun=ctx.MagTwinMarine.create(T,new T.Group(),()=>{},{surfaceZ:0,waveAt:()=>0},
        {...settings,airframe:'Q3000',wingMounts:{...mounts,nose:.7}});
    wingRun.step(.35);
    const flight=wingRun.survey.latest;
    const pose=new T.Quaternion().setFromEuler(new T.Euler(flight.pitch*Math.PI/180,flight.roll*Math.PI/180,
        -flight.yaw*Math.PI/180,'ZXY'));
    const sensed=ctx.MagTwinModels.probes(T,vector(flight.lon,flight.lat,flight.alt),pose,wingRun.plan.wingMounts);
    close(flight.probes[0].distanceTo(sensed[0]),0);
    close(flight.probes[1].distanceTo(sensed[1]),0);
    const expected=ctx.MagTwinField.create(wingRun.coordinates).sample(sensed,wingRun.plan.targets,flight.ms/1000);
    close(flight.d,expected.a-expected.b);
    wingRun.survey.configure({channel:'aResidual'});
    close(flight.y,sensed[0].y);
    wingRun.survey.configure({channel:'b'});
    close(flight.y,sensed[1].y);
    wingRun.dispose();
    console.log('PASS: Q3000 nose #1 / tail #2, yaw, pitch, roll, virtual offsets and matching magnetic geotags');
    const spiral={...settings,mode:'spiral',pitch:20,radius:0,turns:1.25,rotation:0};
    const cw=planner.route(spiral);
    const ccw=planner.route({...spiral,clockwise:false});
    close(cw[0].x,0);close(cw[0].y,15);
    close(cw[64].y,-25);close(cw[128].y,35);
    close(cw.at(-1).distance,Math.PI*(20+30+40*.5));
    close(cw.at(-1).x,40);close(cw.at(-1).y,-5);
    close(ccw.at(-1).x,-40);
    const rotated=planner.route({...spiral,rotation:90});
    close(rotated[0].x,15);close(rotated[0].y,0);
    for(const track of [cw,ccw,rotated]){
        for(const i of [64,128]){
            const joint=track[i], arc=track[i+1].arc, delta=.001;
            const p=planner.arcPosition(arc,joint.distance);
            close(p.x,joint.x);close(p.y,joint.y);
            const l=planner.arcPosition(joint.arc,joint.distance-delta);
            const r=planner.arcPosition(arc,joint.distance+delta);
            close((r.x-p.x)/delta,(p.x-l.x)/delta,1e-4);
            close((r.y-p.y)/delta,(p.y-l.y)/delta,1e-4);
        }
    }
    assert.throws(()=>planner.route({...spiral,pitch:500,turns:50}));
    assert.throws(()=>planner.route({...spiral,airframe:'bad'}));
    assert.throws(()=>planner.route({...spiral,targets:[{id:1,xy:[0,0],selection:{kind:'bad'}}]}));
    console.log('PASS: spiral rotation, both directions, fractional arcs, continuous tangents and exact distance');

    element('setupSimulation').click();
    element('sim_spiral').click();
    element('sim_wing').click();
    assert.equal(element('sim_start').textContent,'中心');
    assert.equal(element('sim_speed').value,18);
    assert(!element('simMounts').hidden);
    assert.equal(element('simBaseline').textContent,'1.827 m');
    element('sim_nose').checkValidity=()=>true;
    change('sim_nose',.72);
    assert(element('simRows').hidden && !element('simSpiral').hidden);
    element('simModel').click();
    assert(!element('review').hidden);
    assert.equal(element('reviewTitle').textContent,'仿真目标');
    element('kind-sphere').click();
    element('reviewClose').click();
    assert(!element('simulation').hidden && element('review').hidden);
    assert.equal(element('simKind').textContent,'未知 · 仅标点');
    element('simModel').click();
    element('estimateYaw').value='35';
    submit('sphere','7','-12');
    assert.equal(element('simKind').textContent,'球体');
    assert.equal(scene.getObjectByName('ManualInterpretations').children.length,0);
    element('simForm').onsubmit({preventDefault(){}});
    frame(100);
    const layer=scene.getObjectByName('ManualInterpretations');
    const selected=layer.children[0];
    assert.equal(selected.userData.kind,'sphere');
    close(selected.position.z,-7);
    close(selected.rotation.z,-35*Math.PI/180);
    const simGroup=scene.getObjectByName('Marine_DEMO');
    const wing=simGroup.getObjectByName('Q3000');
    assert(wing && !simGroup.getObjectByName('UAV_Upright'));
    const lift=wing.getObjectByName('Rotor_FL'),push=wing.getObjectByName('Rotor_P');
    const liftAngle=lift.rotation.z,pushAngle=push.rotation.z;
    const was=wing.position.clone();
    frame(100);
    close(lift.rotation.z,liftAngle);
    assert.notEqual(push.rotation.z,pushAngle);
    const travel=wing.position.clone().sub(was).setZ(0).normalize();
    assert(travel.dot(vector(0,1,0).applyQuaternion(wing.quaternion))>.99);
    api.setCameraMode('follow');frame(600);
    assert(camera.position.distanceTo(wing.position)>4.4);
    api.setCameraMode('target');frame(600);
    close(camera.position.distanceTo(selected.position),1.65);
    element('setupSimulation').click();
    element('simModel').click();
    assert.equal(element('sim_nose').value,.72);
    assert.equal(element('momentN').value,-12);
    assert.equal(element('estimateDepth').value,7);
    assert.equal(element('estimateYaw').value,35);
    element('reviewClose').click();
    element('sim_copter').click();
    element('simCancel').click();
    frame(100);
    assert(simGroup.getObjectByName('Q3000'));
    element('setupSimulation').click();
    element('sim_copter').click();
    element('simModel').click();
    submit('','','');
    element('simForm').onsubmit({preventDefault(){}});
    frame(100);
    assert(!selected.parent && !wing.parent);
    assert(scene.getObjectByName('Marine_DEMO').getObjectByName('UAV_Upright'));
    assert.equal(layer.children.length,0);
    element('setupSimulation').click();
    element('simAdd').click();
    element('simModel').click();
    assert.match(element('observation').textContent,/D02/);
    element('kind-ship').click();
    assert(!element('motionField').hidden);
    element('simSpeed').value='1.5';
    element('simVolume').value='80';
    element('simChi').value='0.24';
    element('estimateYaw').value='90';
    submit('ship','','75');
    element('simPick1').click();
    element('simModel').click();
    assert(element('motionField').hidden);
    submit('submarine','15','99');
    element('simForm').onsubmit({preventDefault(){}});
    frame(100);
    const moving=scene.getObjectByName('Interpreted_Workboat');
    assert(moving && scene.getObjectByName('Interpreted_Submarine'));
    const startX=moving.position.x;
    frame(100);
    close(moving.position.x-startX,.15);
    change('mcJre',true);frame(100);
    assert(!element('compareTargetRow').hidden);
    change('compareTarget','2');frame(100);
    assert.equal(element('truthLabel').textContent,'真值 D02');
    element('setupSimulation').click();
    element('simPick2').click();
    assert.equal(element('simWaveId').textContent,'D02');
    element('simModel').click();
    assert.equal(element('simSpeed').value,1.5);
    assert.equal(element('simVolume').value,80);
    assert.equal(element('simChi').value,.24);
    element('reviewClose').click();
    element('simRemove').click();element('simRemove').click();
    assert(element('simRemove').disabled && element('simModel').disabled);
    assert(element('simWave').hidden && !element('simWaveValue').textContent);
    element('simForm').onsubmit({preventDefault(){}});
    frame(100);
    assert(!moving.parent && !scene.getObjectByName('DemoAnomaly'));
    assert(element('compareTargetRow').hidden && element('trackCompareRow').hidden && element('compareLegend').hidden);
    change('mcJre',false);frame(100);
    assert.equal(layer.children.length,0);
    assert(element('inspectSource').disabled);
    api.setCameraMode('under');frame(100);
    console.log('PASS: independent targets, dynamic ship, susceptibility, removal down to blank background');
    console.log('PASS: simulation picker, cancel, depth, yaw, NED, wing cruise, nose, follow, inspect and rotor/mesh cleanup');
    change('sceneMode','marine');
    const simEvents=[];
    ctx.console={log:value=>simEvents.push(value),info:value=>simEvents.push(value)};
    change('sceneMode','demo');frame(100);
    element('setupSimulation').click();
    element('simReset').click();
    element('simModel').click();
    element('kind-submarine').click();
    assert(!element('response').hidden && !element('verticalField').hidden);
    element('simWander').click();
    element('simSpeed').value='1.5';
    element('simDown').value='0.3';
    element('simDown').oninput();
    for(let k=0;k<10;k++)frame(100);
    assert.match(element('responsePeak').textContent,/峰值 .*nT/);
    element('responseD').click();
    assert.equal(element('responseD').getAttribute('aria-pressed'),'true');
    submit('submarine','12','99');
    const board=element('simChart');
    element('inkSpeed').reportValidity=()=>true;
    const pen=(clientX,clientY)=>({button:0,pointerId:11,clientX,clientY});
    assert(!element('simDraw').hidden);
    element('simDraw').click();
    assert(element('simRun').disabled && !element('simInk').hidden);
    assert.equal(element('inkSpeed').value,1.5);
    board.onpointerdown(pen(200,220));
    board.onpointermove(pen(270,230));
    board.onpointerup(pen(290,180));
    assert(!element('inkDone').disabled);
    element('inkUndo').click();
    assert(element('inkDone').disabled);
    board.onpointerdown(pen(250,200));board.onpointerup(pen(250,200));
    board.onpointerdown(pen(480,240));board.onpointerup(pen(480,240));
    element('inkShuttle').checked=true;
    element('inkClear').click();
    assert(element('inkDone').disabled);
    element('inkUndo').click();element('inkDone').click();
    assert(!element('simRun').disabled && element('simInk').hidden);
    element('simDraw').click();
    assert(element('inkShuttle').checked);
    element('inkClear').click();element('inkCancel').click();
    element('simModel').click();
    assert.equal(element('simDrawn').getAttribute('aria-pressed'),'true');
    assert.equal(element('simDown').value,.3);
    submit('submarine','12','99');
    console.log('PASS: drag and point track, undo, redraw, cancel and reopening the submarine editor');
    element('simRecord').checked=false;
    element('simForm').onsubmit({preventDefault(){}});
    frame(100);
    const simToken=Number(simEvents.filter(v=>v.includes(':begin:')).at(-1).split(':')[1]);
    assert(simToken>0);
    const simulated=scene.getObjectByName('Interpreted_Submarine');
    close(simulated.position.z,-12.03);
    api.setDetection({simToken,complete:false,available:false,count:-1});
    assert(element('detectRun').hidden);
    element('simEnd').click();frame(100);
    assert(simEvents.some(x=>x.startsWith('MAGTWIN_SIM:'+simToken+':finish:')));
    api.setDetection({simToken,complete:true,available:true,busy:false,saved:false,count:-1});
    assert(!element('detectRun').hidden && !element('simSave').disabled);
    element('simSave').onclick({isTrusted:true});
    assert(simEvents.includes('MAGTWIN_SIM:'+simToken+':save:'));
    element('detectRun').onclick({isTrusted:true});
    assert(simEvents.includes('MAGTWIN_DETECT:'+(-simToken)));
    const simPacket={simToken,data:'sim_001.txt',detections:[{index:1,centerLon:120.399734,centerLat:35.800117,
        firstLon:120.398,secondLon:120.402,firstLat:35.799,secondLat:35.802}]};
    entries.length=0;
    api.setEvidence({...simPacket,simToken:simToken-1});
    assert.equal(entries.length,0);
    api.setEvidence(simPacket);frame(100);
    assert(scene.getObjectByName('Marine_DEMO'));
    assert.match(entries[0].textContent,/#01.*35.800117.*120.399734/);
    entries[0].click();
    assert.match(element('observation').textContent,/框内峰值/);
    submit('sphere','7','4');
    assert(!simEvents.some(x=>x.startsWith('MAGTWIN_REVIEW:')));
    api.setDetection({simToken,trashed:true,saved:false,complete:false,available:false,count:-1});
    assert(element('simSave').hidden && element('detectRun').hidden && element('yoloMenu').hidden);
    element('simAgain').click();frame(100);
    assert(element('detectRun').hidden && element('simSave').hidden && element('yoloList').hidden);
    api.setEvidence(simPacket);frame(100);
    assert(element('yoloList').hidden);
    ctx.console=before;
    change('sceneMode','marine');
    console.log('PASS: simulation response, motion, manual save, end detection, WGS84 review and run isolation');
    console.log('PASS: parameterized turns, editable custom track, geographic target, field linkage, restore and isolation');
}
checkPlayback().then(()=>{
// The same model must follow successive native solutions without editing a
// simulation source, switching cameras, or surviving a change of probe.
{
    const original=ctx.console, requests=[];
    ctx.console={log(){},info:s=>{
        if(s.startsWith('MAGTWIN_TRACK:'))requests.push(JSON.parse(s.slice('MAGTWIN_TRACK:'.length)));
    }};
    send({id:null,session:30});
    api.resetSurvey(301,false);
    change('detectorEnabled',false);
    change('mcJre',true);
    assert(!element('trackOptions').hidden && !element('obfOptions').hidden);
    assert.equal(element('trackProbe').value,'a');
    assert(element('trackCompareRow').hidden && element('trackReadoutRow').hidden && element('compareLegend').hidden);
    change('view-objects',true);
    change('style','clear');
    const batch=Array.from({length:121},(_,i)=>{
        const u=(i-60)*.05;
        return sample(i+1,{ms:now-(120-i)*80,lon:120+i*.5/90200,a:50000+30/(1+u*u)**2.5,alt:10});
    });
    api.appendSamples(301,batch);
    api.setCameraMode('overview');
    frame(100);frame(1100);
    const request=requests.find(p=>p.samples);
    assert(request);
    const [ms,x,y]=request.samples[16];
    const response={epoch:request.epoch,id:request.id,points:[{id:request.id,ms,x,y,vx:0,vy:0}]};
    api.trackResult(response);frame(100);
    assert.equal(element('trackStatus').textContent,'初估');
    assert(annotations.includes('MC-JRE'));
    assert(!annotations.some(t=>t.endsWith(' m/s')));
    pickPoint(vector(x,y,.12).project(camera));
    assert(!element('review').hidden);
    assert.equal(element('reviewTitle').textContent,'MC-JRE · 目标判读');
    submit('sphere','','');
    frame(100);
    const layer=scene.getObjectByName('ManualInterpretations');
    const mesh=layer.children[0];
    assert(mesh);
    close(mesh.position.x,x);
    response.points[0].x+=3;
    api.trackResult(response);frame(400);
    assert.equal(layer.children.length,1);
    close(mesh.position.x,x+3);
    const lastMs=batch.at(-1).ms;
    api.trackResult({...response,points:[{...response.points[0],ms:lastMs-9000},
        {id:request.id+1,ms:lastMs,x:x+3,y,vx:.3,vy:.4}]});
    frame(80);
    assert(annotations.includes('0.50 m/s'));
    change('trackProbe','b');frame(100);
    assert.equal(layer.children.length,0);
    api.trackResult(response);frame(100);
    assert(!annotations.includes('MC-JRE'));
    change('mcJre',false);frame(100);
    assert(element('trackOptions').hidden && element('obfOptions').hidden);
    ctx.console=original;
    console.log('PASS: MC-JRE control, pick, bind, revise, change probe, dispose and ignore stale callback');
}
// Missing asset fallback must preserve the location and hide when disconnected.
ctx.MagTwinUAVData = null;
send({ session: 4 });
assert(!scene.getObjectByName('UAV_Upright'));
assert(pose.visible && !pose.children.some(m => m.visible && m.geometry?.type === 'SphereGeometry'));
send({ session: 4, id: null });
assert(!pose.visible);
let deckFreed=0;
scene.getObjectByName('HYH_Deck').material.map.addEventListener('dispose',()=>++deckFreed);
events.pagehide();
assert.equal(deckFreed,1);
assert.equal(scene.children.length, 0);
}).catch(error=>{console.error(error);process.exitCode=1;});
