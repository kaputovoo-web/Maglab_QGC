// Session-local interpretation layer. A sample location is not a measured target depth.
(function (global) {
    'use strict';
    const {catalog,isSurface}=global.MagTwinTargets;
    function create(T,scene,el,inspect) {
        const panel=el('review'), form=el('reviewForm'), choices=el('kindChoices'), depth=el('estimateDepth');
        const moment=el('moment'), yaw=el('estimateYaw'), message=el('reviewMessage');
        const records=new Map(), candidates=[], pool=global.MagTwinTargets.create(T);
        const preview=global.MagTwinPreview.create(T,el,pool);
        let latestState=null, editing=null, epoch=0, selectedKind='';
        function centerOf(mesh){
            const kind=mesh.userData.kind;
            if(catalog[kind].vessel)return mesh.geometry.boundingBox.getCenter(new T.Vector3())
                .applyQuaternion(mesh.quaternion).add(mesh.position);
            if(kind==='ship'){
                const center=mesh.position.clone();
                center.z+=5;
                return center;
            }
            return mesh.position;
        }
        function focus(mesh){
            const kind=mesh.userData.kind;
            inspect(centerOf(mesh),isSurface(kind)||kind==='submarine'||kind==='wreck',
                catalog[kind].vessel?mesh.geometry.boundingBox.getSize(new T.Vector3()).length()/2:0);
        }
        const buttons=new Map(), folders=new Map(), search=el('targetSearch');
        const apply=el('applyReview');
        async function selectKind(kind){
            const token=++epoch, info=catalog[kind];
            const datum=k=>isSurface(k)?'船底深度':k==='wreck'?'残骸底深':k==='submarine'?'艇心深度':'估计深度';
            if(datum(selectedKind)!==datum(kind))depth.value='';
            selectedKind=kind;
            el('depthTitle').textContent=datum(kind)+' · m';
            depth.placeholder=isSurface(kind)?'默认浮于水面':'未知';
            for(const [key,button] of buttons)button.setAttribute('aria-pressed',String(key===kind));
            message.textContent='';
            preview.clear();
            el('unknownTarget').hidden=!!kind;
            el('modelName').textContent=info.title;
            const state=el('modelState');
            state.textContent=kind?'加载中…':'';
            apply.disabled=!!kind;
            if(!kind)return;
            try{
                const loading=global.MagTwinTargets.load(kind);
                if(loading)await loading;
                if(epoch!==token)return;
                preview.show(kind);
                state.textContent='';
                apply.disabled=false;
            }catch(error){
                if(epoch===token){
                    preview.clear();
                    state.textContent='加载失败 · 重新选择以重试';
                    console.warn(error.message);
                }
            }
        }
        // A collapsible file list within the WebEngine surface avoids native popup focus issues.
        for(const [key,info] of Object.entries(catalog)){
            const button=document.createElement('button');
            button.type='button';
            button.id='kind-'+(key||'unknown');
            button.textContent=info.title;
            button.title=info.file?info.file+'.blend':info.title;
            button.onclick=()=>selectKind(key);
            if(info.folder && !folders.has(info.folder)){
                const folder=document.createElement('details'), title=document.createElement('summary');
                title.textContent=info.folder;
                folder.open=info.folder!=='参考模型';
                folder.appendChild(title);
                choices.appendChild(folder);
                folders.set(info.folder,folder);
            }
            (folders.get(info.folder)||choices).appendChild(button);
            buttons.set(key,button);
        }
        function filter(){
            const normalize=s=>s.toLowerCase().replace(/[ ._-]/g,'');
            const query=normalize(search.value);
            for(const folder of folders.values())folder.hidden=true;
            let count=0;
            for(const [key,button] of buttons){
                const info=catalog[key], folder=folders.get(info.folder);
                button.hidden=!normalize([info.title,button.title,info.folder].join(' ')).includes(query);
                if(!button.hidden){
                    count++;
                    if(folder){
                        folder.hidden=false;
                        if(query||key===selectedKind)folder.open=true;
                    }
                }
            }
            el('noTargets').hidden=!!count;
        }
        search.addEventListener('input',filter);
        search.addEventListener('keydown',event=>{
            if(event.key!=='Enter'||event.isComposing)return;
            event.preventDefault();
            const first=[...buttons.values()].find(button=>!button.hidden);
            first?.click();
        });
        const group=new T.Group();
        group.name='ManualInterpretations';
        scene.add(group);
        function remove(key) {
            const mesh=records.get(key)?.mesh;
            pool.release(mesh);
            records.delete(key);
        }
        function close(){
            ++epoch;
            editing=null;
            preview.clear();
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
                     (d.data?'  ·  '+d.data.split(/[\\/]/).pop():'')};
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
            el('observation').title=item.key.data||item.file||'';
            el('observation').textContent=item.text+'\n纬度 '+lat.toFixed(6)+'°  ·  经度 '+lon.toFixed(6)+'°';
            selectKind(record?.kind??'');
            search.value='';
            filter();
            depth.value=record?.depth??'';
            moment.value=record?.moment??'';
            yaw.value=record?.yaw??'';
            message.textContent='';
            el('inspect').disabled=!record?.mesh;
            el('undoReview').disabled=!record;
            panel.hidden=false;
            panel.scrollTop=0;
            choices.scrollTop=0;
            buttons.get(selectedKind).scrollIntoView?.({block:'nearest'});
        }
        form.onsubmit=event=>{
            event.preventDefault();
            if(!editing||apply.disabled)return;
            const kind=selectedKind, z=depth.value===''?null:Number(depth.value);
            const m=moment.value===''?null:Number(moment.value), heading=yaw.value===''?null:Number(yaw.value);
            if((kind && !Object.hasOwn(catalog,kind)) || (z!==null && !(z>0 && z<=10000)) ||
               (m!==null && !(Number.isFinite(m)&&m>=0)) || (heading!==null && !(heading>=0&&heading<360))){
                message.textContent='请检查深度、磁矩和方向的数值范围';
                return;
            }
            const key=editing.key;
            if(!records.has(key) && records.size>=32){message.textContent='最多保留 32 条标注，请先撤销旧标注';return;}
            const mesh=kind && (isSurface(kind)||z!==null)?pool.acquire(kind):null;
            if(mesh){
                global.MagTwinTargets.position(mesh,editing,z,heading);
                group.add(mesh);
            }
            remove(key);
            if(kind||m!==null||z!==null||heading!==null)
                records.set(key,{mesh,kind,depth:z,moment:m,yaw:heading,item:editing});
            archive(editing,records.has(key)?'confirm':'remove',records.get(key));
            close();
            if(mesh)focus(mesh);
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
            function isClose(mesh){
                const range=Math.max(mesh.geometry.boundingSphere.radius*5,2.5);
                return state.distance<range && centerOf(mesh).distanceTo(state.center)<.4;
            }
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
                    record?.kind && isSurface(record.kind)?' · 水面示意':' · 深度未知';
                const title=record?.kind?'人工 · '+catalog[record.kind].title+detail:item.candidate?item.key.label+' · 待判读':'磁异常点 · 待判读';
                const color=record?.kind?'#73fff1':'#ffcc6c';
                const inspecting=record?.mesh && state.camera.position.distanceTo(pos)<3;
                const hullView=record?.mesh && isClose(record.mesh);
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
                add({key:demo,demo:true,x:q.x,y:q.y,location:demo.coordinates(q),text:'DEMO · 模拟异常点'},records.get(demo));
            }
            if(editing && editing.key!==demo && !records.has(editing.key))add(editing);
            const inspectingModel=group.children.some(mesh=>mesh.visible && isClose(mesh));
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
        function renderPreview(renderer){
            try{
                preview.render(renderer);
            }catch(error){
                // A failed preview must never interrupt the main flight scene.
                preview.clear();
                el('modelState').textContent='预览失败 · 重新选择以重试';
                apply.disabled=true;
                console.warn(error.message);
            }
        }
        return {begin,draw,reset,resetDemo,renderPreview,candidate:d=>open(candidate(d)),syncVisibility,close,pick,review:(state,q)=>open(sample(state,q))};
    }
    global.MagTwinReview={create};
})(window);
