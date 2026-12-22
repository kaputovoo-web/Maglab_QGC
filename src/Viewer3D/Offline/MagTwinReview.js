// Session-local interpretation layer. A sample location is not a measured target depth.
(function (global) {
    'use strict';
    const names={'':'未知 · 仅标点',ship:'船体',submarine:'潜艇', sphere:'球体', cylinder:'圆柱体', box:'箱体', original:'450 mm 参考体'};
    function create(T,scene,el,inspect) {
        const panel=el('review'), form=el('reviewForm'), choices=el('kindChoices'), depth=el('estimateDepth');
        const moment=el('moment'), yaw=el('estimateYaw'), message=el('reviewMessage');
        const records=new Map(), candidates=[];
        let latestState=null;
        let editing=null, epoch=0, asset, selectedKind='';
        let hull=null, submarine=null;
        function centerOf(mesh){
            if(!mesh.userData.hull)return mesh.position;
            const center=mesh.position.clone();
            center.z+=5;
            return center;
        }
        function focus(mesh){
            inspect(centerOf(mesh),!!(mesh.userData.hull||mesh.userData.submarine));
        }
        // Inline controls avoid native popups escaping Qt WebEngine's focus area.
        const buttons=new Map();
        function selectKind(kind){
            if((selectedKind==='ship')!==(kind==='ship'))depth.value='';
            selectedKind=kind;
            el('depthTitle').textContent=kind==='ship'?'船底深度 · m':'估计深度 · m';
            depth.placeholder=kind==='ship'?'水面示意 · 2.15':'未知';
            for(const [key,button] of buttons)button.setAttribute('aria-pressed',String(key===kind));
            message.textContent='';
        }
        for(const [key,title] of Object.entries(names)){
            const button=document.createElement('button');
            button.type='button';
            button.id='kind-'+(key||'unknown');
            button.textContent=title;
            button.onclick=()=>selectKind(key);
            choices.appendChild(button);
            buttons.set(key,button);
        }
        const group=new T.Group();
        group.name='ManualInterpretations';
        scene.add(group);
        function remove(key) {
            const mesh=records.get(key)?.mesh;
            if(mesh) {
                mesh.removeFromParent();
                if(!group.children.some(m=>m.geometry===mesh.geometry)){
                    mesh.geometry.dispose();
                    mesh.material.dispose();
                    if(mesh.userData.hull)hull=null;
                    if(mesh.userData.submarine)submarine=null;
                }
            }
            records.delete(key);
        }
        function close(){
            ++epoch;
            editing=null;
            panel.hidden=true;
            el('applyReview').disabled=false;
        }
        function reset(){
            latestState=null;
            close();
            for(const key of records.keys())remove(key);
            candidates.length=0;
        }
        function archive(item,action,record){
            if(!item || item.demo)return;
            const {lon,lat}=item.location;
            console.info('MAGTWIN_REVIEW:'+JSON.stringify({action,lon,lat,
                origin:item.candidate?'YOLO':item.key.source,sourceFile:item.key.data||item.file,
                id:item.key.id??item.key.seq,confidence:item.key.confidence,ms:item.key.ms,
                measurement:item.measurement,channel:item.channel,value:item.value,kind:record?.kind||null,depth:record?.depth,
                moment:record?.moment,yaw:record?.yaw}));
        }
        function candidate(d){
            return {key:d,x:d.x,y:d.y,location:d,candidate:true,
                text:'YOLO · '+d.label+'  '+(Number.isFinite(d.confidence)?(100*d.confidence).toFixed(1)+'%':'')+
                     '\n'+(d.data||'')+' · 待人工判读'};
        }
        // Compare only samples from this survey inside the reported geographic
        // box. Keep the proposed location and the measured position separate.
        function strongestSample(d) {
            if(!latestState?.matchSurvey || !d.bounds)return null;
            const [west,south,east,north]=d.bounds;
            const s=latestState.survey;
            let best=null, amplitude=-1;
            for(const q of s.history){
                if(q.x===undefined || q.recorded===false ||
                   !(q.lon>=west && q.lon<=east && q.lat>=south && q.lat<=north))continue;
                const delta=Math.abs(s.deviation(q));
                if(delta>amplitude){best=q;amplitude=delta;}
            }
            return best && {lon:best.lon,lat:best.lat,seq:best.seq,ms:best.ms,channel:s.label,
                value:s.value(best),deviation:s.deviation(best)};
        }
        function open(item) {
            close();
            if(item.candidate){
                const measurement=strongestSample(item.key);
                item={...candidate(item.key),measurement};
                if(measurement)item.text+='\n框内峰值 #'+measurement.seq+' · '+measurement.channel+
                    ' '+measurement.value.toFixed(2)+' nT';
            }
            editing=item;
            const record=records.get(item.key);
            const {lon,lat}=item.location;
            el('observation').textContent=item.text+'\n纬度 '+lat.toFixed(6)+'°  ·  经度 '+lon.toFixed(6)+'°';
            selectKind(record?.kind??'');
            depth.value=record?.depth??'';
            moment.value=record?.moment??'';
            yaw.value=record?.yaw??'';
            message.textContent='';
            el('inspect').disabled=!record?.mesh;
            el('undoReview').disabled=!record;
            panel.hidden=false;
        }
        // Generated in Blender, +Y forward, Z up. Decode only on first interpretation.
        function submarineMesh(){
            const [raw,faces]=global.MagTwinSubmarine.map(s=>Uint8Array.from(atob(s),c=>c.charCodeAt(0)));
            const view=new DataView(raw.buffer), count=raw.length/12;
            const pos=new Float32Array(3*count), normal=new Int8Array(3*count), color=new Uint8Array(3*count);
            for(let i=0;i<count;i++)for(let axis=0;axis<3;axis++){
                pos[3*i+axis]=view.getInt16(12*i+axis*2,true)/1000;
                normal[3*i+axis]=view.getInt8(12*i+6+axis);
                color[3*i+axis]=raw[12*i+9+axis];
            }
            const geometry=new T.BufferGeometry();
            geometry.setAttribute('position',new T.BufferAttribute(pos,3));
            geometry.setAttribute('normal',new T.BufferAttribute(normal,3,true));
            geometry.setAttribute('color',new T.BufferAttribute(color,3,true));
            geometry.setIndex(new T.BufferAttribute(new Uint16Array(faces.buffer),1));
            geometry.computeBoundingSphere();
            const mesh=new T.Mesh(geometry,new T.MeshPhongMaterial({vertexColors:true,shininess:28,side:T.DoubleSide}));
            mesh.name='Interpreted_Submarine';
            mesh.userData.submarine=true;
            return mesh;
        }
        function make(kind) {
            if(kind==='submarine'){
                if(!submarine)submarine=submarineMesh();
                return submarine.clone();
            }
            if(kind==='ship'){
                // One local hull buffer shared by all manual ship annotations.
                if(!hull)hull=global.MagTwinModels.createDemoMesh(T,'S');
                const mesh=hull.clone();
                mesh.name='Interpreted_Workboat';
                mesh.userData.hull=true;
                return mesh;
            }
            if(kind==='original')return global.MagTwinModels.createDemoMesh(T,'X');
            const geometry=kind==='sphere'?new T.SphereGeometry(.22,24,16):
                kind==='cylinder'?new T.CylinderGeometry(.13,.13,.66,24):new T.BoxGeometry(.4,.54,.28);
            return new T.Mesh(geometry,new T.MeshPhongMaterial({color:0xf6b64a,shininess:30}));
        }
        function loadReference() {
            if(!asset)asset=new Promise((resolve,reject)=>{
                const script=document.createElement('script');
                script.src='MagTwinSceneData.js';
                script.onload=resolve;
                script.onerror=()=>{asset=null;reject(Error('本地参考模型加载失败'));};
                document.head.appendChild(script);
            });
            return asset;
        }
        form.onsubmit=async event=>{
            event.preventDefault();
            if(!editing)return;
            const kind=selectedKind, z=depth.value===''?null:Number(depth.value);
            const m=moment.value===''?null:Number(moment.value), heading=yaw.value===''?null:Number(yaw.value);
            if((kind && !Object.hasOwn(names,kind)) || (z!==null && !(z>0 && z<=10000)) ||
               (m!==null && !(Number.isFinite(m)&&m>=0)) || (heading!==null && !(heading>=0&&heading<360))){
                message.textContent='请检查深度、磁矩和方向的数值范围';
                return;
            }
            const key=editing.key, token=epoch;
            if(!records.has(key) && records.size>=32){message.textContent='最多保留 32 条标注，请先撤销旧标注';return;}
            el('applyReview').disabled=true;
            try {
                if((kind==='ship' || (kind==='original' && z!==null)) && !global.MagTwinSceneData)await loadReference();
                if(epoch!==token)return;
                const mesh=kind && (kind==='ship'||z!==null)?make(kind):null;
                if(mesh){
                    mesh.position.set(editing.x,editing.y,-(z??2.15));
                    // The exported workboat bow points along +X. Headings are clockwise from north.
                    mesh.rotation.z=((kind==='ship'?90:0)-(heading??0))*Math.PI/180;
                    mesh.userData.interpretation=true;
                    group.add(mesh);
                }
                remove(key);
                if(kind||m!==null||z!==null||heading!==null)
                    records.set(key,{mesh,kind,depth:z,moment:m,yaw:heading,item:editing});
                archive(editing,records.has(key)?'confirm':'remove',records.get(key));
                close();
                if(mesh)focus(mesh);
            } catch(e) {
                if(epoch===token)message.textContent=e.message;
            } finally {
                if(epoch===token)el('applyReview').disabled=false;
            }
        };
        el('inspect').onclick=()=>{const q=records.get(editing?.key)?.mesh;if(q){close();focus(q);}};
        el('undoReview').onclick=()=>{if(editing){archive(editing,'remove');remove(editing.key);}close();};
        el('reviewClose').onclick=close;
        function syncVisibility(options){
            group.visible=options.style!=='natural';
        }
        function resetDemo(key){
            if(!key)return;
            close();
            remove(key);
            candidates.length=0;
        }
        function begin(state){
            latestState=state;
            candidates.length=0;
            const {survey,demo}=state;
            // Expire picks and models when their original sample leaves the bounded history.
            const valid=key=>key===demo || state.fixes.includes(key) || (key && key.ms>=survey.history[0]?.ms && key.ms<=survey.latest.ms &&
                survey.history.includes(key));
            if(editing && !valid(editing.key))close();
            for(const key of records.keys())if(!valid(key))remove(key);
            for(const [key,r] of records)if(r.mesh)r.mesh.visible=key!==demo||state.settings.target;
        }
        function draw(state,project,c,peaks) {
            const {survey,demo,settings:o}=state;
            function add(item,record,automatic=false) {
                if(editing && editing.key!==item.key)return;
                const pos=record?.mesh?centerOf(record.mesh):{x:item.x,y:item.y,z:.12};
                const point=project(pos);
                if(!point)return;
                const [x,y]=point;
                const nearby=(dx,dy)=>candidates.some(q=>Math.abs(x-q.point[0])<dx && Math.abs(y-q.point[1])<dy);
                if(automatic && nearby(26,26))return;
                const label=!nearby(146,28);
                candidates.push({point,item});
                const detail=record?.depth!=null?'  −'+record.depth+' m':
                    record?.kind==='ship'?' · 水面示意':' · 深度未知';
                const title=record?.kind?'人工 · '+names[record.kind]+detail:item.candidate?item.key.label+' · 待判读':'磁异常点 · 待判读';
                const color=record?.kind?'#73fff1':'#ffcc6c';
                const inspecting=record?.mesh && state.camera.position.distanceTo(pos)<3;
                const hullView=(record?.mesh?.userData.hull||record?.mesh?.userData.submarine) && state.distance<85 && pos.distanceTo(state.center)<.4;
                c.strokeStyle=c.fillStyle=color;
                c.beginPath();c.arc(x,y,inspecting?22:10,0,2*Math.PI);c.stroke();
                if(!record?.mesh){c.beginPath();c.arc(x,y,4,0,2*Math.PI);c.fill();}
                if(label && o.objects && y>140 && y<innerHeight-76){
                    const left=x>innerWidth-270;
                    c.textAlign=left?'right':'left';
                    // Keep the label beside a close-up model, clear of the central pitch ladder.
                    const dx=inspecting?Math.max(60,innerHeight*.095):16;
                    const labelY=hullView?Math.max(150,y-innerHeight*.21):y+(inspecting?4:-12);
                    c.fillText(title,x+(left?-dx:dx),labelY);
                    c.textAlign='left';
                }
            }
            for(const [key,r] of records)if(key!==demo)add(r.item,r);
            if(o.candidateLayer && !editing){
                for(const d of state.fixes)if(!records.has(d))add(candidate(d),null,true);
            }
            if(demo && o.target) {
                const q=demo.target.position;
                add({key:demo,demo:true,x:q.x,y:q.y,location:demo.coordinates(q),text:'DEMO · 模拟异常点，深度未知'},records.get(demo));
            }
            if(editing && editing.key!==demo && !records.has(editing.key))add(editing);
            const inspectingModel=group.children.some(mesh=>mesh.visible &&
                state.distance<(mesh.userData.hull?85:2.5) && centerOf(mesh).distanceTo(state.center)<.4);
            if(!inspectingModel && !editing)
                for(const {point:q} of peaks)if(!records.has(q))add(sample(state,q),null,true);
        }
        function sample(state,q){
            const s=state.survey;
            return {key:q,x:q.x,y:q.y,demo:!!state.demo,channel:s.label,value:s.value(q),file:state.file,location:state.demo?state.demo.coordinates(q):q,
                text:(state.source==='SITL'?'仿真':state.source)+'  #'+q.seq+'  '+s.label+' '+s.value(q).toFixed(2)+' '+state.unit+
                    '\n相对色标中心偏差  '+(s.value(q)-s.mid).toFixed(2)+' '+state.unit};
        }
        function pick(x,y){
            let best=20, hit=null;
            for(const {point,item} of candidates){
                const d=Math.hypot(point[0]-x,point[1]-y);
                if(d<best){hit=item;best=d;}
            }
            if(hit && editing?.key!==hit.key)open(hit);
            return !!hit;
        }
        return {begin,draw,reset,resetDemo,candidate:d=>open(candidate(d)),syncVisibility,close,pick,review:(state,q)=>open(sample(state,q))};
    }
    global.MagTwinReview={create};
})(window);
