// node src/Viewer3D/Offline/tests/targets.cjs
// Exercise the asynchronous WebEngine resource boundary without a display server.
const T=require('../three.min.js');
const fs=require('node:fs');
const path=require('node:path');
const vm=require('node:vm');
const assert=require('node:assert/strict');
const elements=new Map(), loads=new Map();
function el(name){
    if(!elements.has(name))elements.set(name,{
        set id(key){elements.set(key,this);}, value:'',hidden:false,appendChild(){},remove(){},
        addEventListener(name,fn){this[name]=fn;},setAttribute(){},setPointerCapture(){},
        getContext:()=>({clearRect(){},drawImage(){}})
    });
    return elements.get(name);
}
const events=new EventTarget(), requests=[];
const context=vm.createContext({atob,Event,clearTimeout,setTimeout,
    addEventListener:events.addEventListener.bind(events),dispatchEvent:events.dispatchEvent.bind(events),
    console:{warn(){},info(message){requests.push(message);}},document:{createElement:()=>el(Symbol()),
    head:{appendChild(script){loads.set(script.src,script);}}}});
context.window=context;
function load(file){
    vm.runInContext(fs.readFileSync(path.join(__dirname,'..',file),'utf8'),context);
}
for(const name of ['MagTwinModels','MagTwinTargets','MagTwinPreview','MagTwinSignal','MagTwinReview'])load(name+'.js');
const {colorFor,marker}=context.MagTwinReview;
const colors=[{}, {obf:true}, {candidate:true}].map(colorFor);
assert.equal(new Set(colors).size,3);
assert(!colors.includes('#ffda7c'));
const marks=[];
const pen=new Proxy({},{get:(self,key)=>self[key]??((...args)=>marks.push([key,...args]))});
marker(pen,40,50,colors[0],8);
assert.deepEqual(marks.filter(q=>q[0]==='lineTo'),[['lineTo',48,50],['lineTo',40,58],['lineTo',32,50]]);
assert.equal(marks.filter(q=>q[0]==='arc').length,1);
marks.length=0;
marker(pen,40,50,colors[1],11,true);
assert(!marks.some(q=>q[0]==='fill'));
console.log('PASS: distinct detection colours, diamond geometry and open model marker');
const {sourceMarker,sourceColor}=context.MagTwinTargets;
const boat=sourceColor({motionCategory:'surface'}), submerged=sourceColor({motionCategory:'submerged'});
assert.notEqual(boat,submerged);
marks.length=0;
sourceMarker(pen,40,50,boat,9,true,true);
assert.equal(marks.filter(q=>q[0]==='arc').length,5);
assert(!marks.some(q=>q[0]==='fill'));
marks.length=0;
sourceMarker(pen,40,50,submerged,9);
assert(marks.some(q=>q[0]==='fill'));
console.log('PASS: simulation surface/depth colours and open reticle on a selected model');
const scene=new T.Scene(), review=context.MagTwinReview.create(T,scene,el,()=>{});
const candidate={x:2,y:4,lon:120,lat:35,label:'#02'};
const canvas=el('modelPreview');
canvas.clientWidth=460;
canvas.clientHeight=308;
let frames=0,zoom,angle,model;
const viewport=new T.Vector4(0,0,1240,890), scissor=viewport.clone();
const renderer={
    domElement:{height:1335},test:false,getScissorTest(){return this.test;},setScissorTest(v){this.test=v;},
    getViewport:v=>v.copy(viewport),getScissor:v=>v.copy(scissor),getPixelRatio:()=>1.5,
    setViewport(...args){if(args.length===1)viewport.copy(args[0]);else viewport.set(...args);},
    setScissor(...args){if(args.length===1)scissor.copy(args[0]);else scissor.set(...args);},
    render(preview,camera){
        assert(this.test);
        assert.equal(viewport.z,canvas.clientWidth);
        assert(scissor.equals(viewport));
        ++frames;
        model=preview.children.find(child=>child.isMesh);
        preview.updateMatrixWorld();
        camera.updateMatrixWorld();
        angle=camera.quaternion.clone();
        zoom=camera.right;
        if(frames===1){
            const pos=model.geometry.attributes.position;
            for(let i=0;i<pos.count;i++){
                const v=new T.Vector3().fromBufferAttribute(pos,i).applyMatrix4(model.matrixWorld).project(camera);
                assert(Math.max(Math.abs(v.x),Math.abs(v.y),Math.abs(v.z))<1);
            }
        }
    }
};
async function run(){
    review.candidate(candidate);
    assert.equal(loads.size,0);
    el('kind-container').onclick();
    assert(el('applyReview').disabled);
    el('kind-trawler').onclick();
    load('Fishing_Trawler.js');
    loads.get('Fishing_Trawler.js').onload();
    await Promise.resolve();
    assert(!el('applyReview').disabled);
    load('Container_Ship.js');
    loads.get('Container_Ship.js').onload();
    await Promise.resolve();
    review.renderPreview(renderer);
    assert.equal(model.userData.kind,'trawler');
    assert.equal(scene.getObjectByName('ManualInterpretations').children.length,0);
    assert.deepEqual(viewport.toArray(),[0,0,1240,890]);
    assert(viewport.equals(scissor)&&!renderer.test);
    assert.equal(canvas.width,690);
    review.renderPreview(renderer);
    assert.equal(frames,1);
    const initial=angle;
    canvas.pointerdown({pointerId:1,button:0,clientX:10,clientY:20});
    canvas.pointermove({pointerId:1,clientX:64,clientY:54});
    canvas.pointerup({pointerId:1});
    review.renderPreview(renderer);
    assert(initial.angleTo(angle)>.1);
    const before=zoom;
    canvas.wheel({deltaY:-100,preventDefault(){}});
    review.renderPreview(renderer);
    assert(zoom<before);
    el('previewReset').onclick();
    review.renderPreview(renderer);
    assert(initial.angleTo(angle)<1e-6);
    canvas.clientWidth=220;
    review.renderPreview(renderer);
    assert.equal(canvas.width,330);
    let freed=0;
    model.geometry.addEventListener('dispose',()=>++freed);
    el('kind-wreck').onclick();
    assert.equal(freed,1);
    review.close();
    load('Shipwreck.js');
    loads.get('Shipwreck.js').onload();
    await Promise.resolve();
    assert(canvas.hidden);
    review.candidate(candidate);
    el('kind-destroyer').onclick();
    loads.get('Destroyer.js').onerror();
    await Promise.resolve();
    assert(el('applyReview').disabled);
    el('kind-destroyer').onclick();
    load('Destroyer.js');
    loads.get('Destroyer.js').onload();
    await Promise.resolve();
    assert(!el('applyReview').disabled);
    review.renderPreview(renderer);
    assert.equal(model.userData.kind,'destroyer');
    review.reset();
    assert(!model.parent);
    // Native models use opaque IDs, not names or paths. Deliver two packets as WebEngine would.
    load('MagTwinPlan.js');
    load('MagTwinField.js');
    const lib=context.MagTwinTargets, id='user_'+'c'.repeat(32);
    const data={id,title:'勘探船',faces:2049,bow:90,category:'surface'};
    lib.syncLibrary([data,{...data,id:'ship'},{...data,id:'../unknown'}]);
    assert.equal(lib.catalog.ship.title,'近海工作船');
    assert(!lib.catalog['../unknown']);
    assert(lib.isSurface(id));
    review.candidate(candidate);
    const pick=el('kind-'+id);
    assert.equal(pick.textContent,data.title);
    const wait=pick.onclick();
    const [prefix,kind,token]=requests.shift().split(':');
    assert.equal(prefix,'MAGTWIN_MODEL');
    assert.equal(kind,id);
    assert(el('applyReview').disabled);
    const bytes=Buffer.alloc(data.faces*48);
    for(let p=0;p<bytes.length;p+=48){
        bytes.writeFloatLE(-2,p); bytes.writeFloatLE(-1,p+8);
        bytes.writeFloatLE(2,p+16); bytes.writeFloatLE(1,p+24);
        bytes.writeFloatLE(1,p+36);
        bytes[p+12]=142;
    }
    lib.receiveMesh(id,+token+1,0,'');
    lib.receiveMesh(id,+token,98304,'');
    lib.receiveMesh(id,+token,0,bytes.subarray(0,98304).toString('base64'));
    assert.equal(requests.shift(),'MAGTWIN_MODEL:'+id+':'+token+':98304');
    lib.syncLibrary([{...data,title:'观测船 <02>'}]);
    assert.equal(pick.textContent,'观测船 <02>');
    assert.equal(el('modelName').textContent,pick.textContent);
    lib.receiveMesh(id,+token,98304,bytes.subarray(98304).toString('base64'));
    await wait;
    review.renderPreview(renderer);
    assert.equal(model.userData.kind,id);
    assert.equal(model.geometry.attributes.position.count,data.faces*3);
    assert.equal(model.geometry.attributes.color.array[0],142);
    assert.equal(lib.catalog[id].bytes,undefined);
    el('reviewForm').onsubmit({preventDefault(){}});
    const hull=scene.getObjectByName('ManualInterpretations').children[0];
    assert.equal(hull.geometry,model.geometry);
    assert.equal(hull.position.z,.5);
    assert.equal(hull.rotation.z,Math.PI/2);
    assert.equal(JSON.parse(requests.shift().split('MAGTWIN_REVIEW:')[1]).modelName,pick.textContent);
    // The same mesh is now shared between a confirmed mark and an open preview.
    review.candidate(candidate);
    let disposed=0;
    hull.geometry.addEventListener('dispose',()=>++disposed);
    pick.remove=()=>{pick.removed=true;};
    lib.syncLibrary([]);
    assert(pick.removed && !lib.catalog[id] && !hull.parent);
    assert.equal(disposed,1);
    assert.equal(el('modelName').textContent,lib.catalog[''].title);
    assert(canvas.hidden && !el('applyReview').disabled);
    assert.equal(lib.catalog.ship.title,'近海工作船');
    review.reset();

    const plan=context.MagTwinPlan.defaults(), target=plan.targets[0];
    const under=id.replace('cc','ab'), fixed=id.replace('cc','cd');
    lib.syncLibrary([{...data,id:under,category:'underwater'},{...data,id:fixed,category:'fixed'}]);
    Object.assign(target.selection,{kind:under,downSpeed:1,speed:2});
    context.localStorage={getItem:()=>JSON.stringify(plan)};
    assert.equal(context.MagTwinPlan.load().targets[0].selection.kind,under);
    assert.equal(context.MagTwinField.sourcePosition(target,2).z,-10);
    assert(!lib.validSource({...target.selection,kind:fixed}));
    assert(lib.validSource({...target.selection,kind:fixed,downSpeed:0,speed:0}));
    const failed=lib.load(fixed);
    lib.receiveMesh(fixed,Number(requests.shift().split(':')[2]),0,'');
    await assert.rejects(failed,/本地模型读取失败/);
    plan.length=220;
    Object.assign(target.selection,{motion:'drawn',track:[[0,7],[10,8]],shuttle:true});
    const stale=lib.load(under);
    const staleToken=Number(requests.shift().split(':')[2]);
    lib.syncLibrary([]);
    await assert.rejects(stale,/本地模型读取失败/);
    lib.receiveMesh(under,staleToken,0,bytes.subarray(0,98304).toString('base64'));
    assert(!lib.catalog[under]);
    const restored=context.MagTwinPlan.load(), marker=restored.targets[0];
    assert.equal(restored.length,220);
    assert.equal(marker.selection.kind,'');
    assert.equal(marker.selection.momentNED[2],1200);
    assert.equal(marker.selection.track.length,2);
    assert.equal(context.MagTwinField.sourcePosition(marker,2).z,-10);
    assert(lib.validSource(marker.selection));
    console.log('PASS: deleted model released, in-flight request cancelled, route and moving point retained');
    console.log('PASS: local mesh packets, rename, manual placement, shared geometry, simulation restore and depth');
    console.log('PASS: lazy assets, reordered loads, failure/retry, independent orbit, zoom, reset, resize, scissor and release');
}
run().catch(error=>{console.error(error);process.exitCode=1;});
