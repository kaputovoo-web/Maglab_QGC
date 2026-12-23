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
const context=vm.createContext({atob,document:{createElement:()=>el(Symbol()),
    head:{appendChild(script){loads.set(script.src,script);}}}});
context.window=context;
function load(file){
    vm.runInContext(fs.readFileSync(path.join(__dirname,'..',file),'utf8'),context);
}
for(const name of ['MagTwinModels','MagTwinTargets','MagTwinPreview','MagTwinReview'])load(name+'.js');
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
    console.log('PASS: lazy assets, reordered loads, failure/retry, independent orbit, zoom, reset, resize, scissor and release');
}
run().catch(error=>{console.error(error);process.exitCode=1;});
