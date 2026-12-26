// Session-local interpretation layer. A sample location is not a measured target depth.
(function (global) {
    'use strict';
    const {catalog,isSurface,isSubmersible,detachMissing,sourceMarker,sourceColor}=global.MagTwinTargets;
    // Use the same source colours on the scene, north-up inset and signal strip.
    // A round centre distinguishes a detection from the gold, square-centred track.
    function colorFor(item){
        return item.candidate?'#8acbff':item.obf?global.MagTwinSignal.obfColor:'#ff9275';
    }
    function marker(c,x,y,color,r,open=false){
        c.save();
        c.lineJoin='round';
        c.beginPath();
        c.moveTo(x,y-r);c.lineTo(x+r,y);c.lineTo(x,y+r);c.lineTo(x-r,y);c.closePath();
        c.strokeStyle='#062337';c.lineWidth=4.6;c.stroke();
        if(!open){c.fillStyle='#092438dc';c.fill();}
        c.strokeStyle=color;c.lineWidth=2;c.stroke();
        if(!open){
            c.beginPath();c.arc(x,y,r*.29,0,Math.PI*2);c.fillStyle=color;c.fill();
        }
        c.restore();
    }
    function create(T,scene,el,inspect) {
        const panel=el('review'), form=el('reviewForm'), choices=el('kindChoices'), depth=el('estimateDepth');
        const moments=['N','E','D'].map(axis=>el('moment'+axis));
        const yaw=el('estimateYaw'), message=el('reviewMessage');
        const records=new Map(), candidates=[], pool=global.MagTwinTargets.create(T);
        const preview=global.MagTwinPreview.create(T,el,pool);
        let latestState=null, editing=null, epoch=0, selectedKind='',configure=null,activeDemo=null;
        function centerOf(mesh){
            const kind=mesh.userData.kind;
            if((catalog[kind].vessel||catalog[kind].imported))return mesh.geometry.boundingBox.getCenter(new T.Vector3())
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
            inspect(centerOf(mesh),isSurface(kind)||isSubmersible(kind)||kind==='wreck',
                (catalog[kind].vessel||catalog[kind].imported)?mesh.geometry.boundingBox.getSize(new T.Vector3()).length()/2:0);
        }
        const buttons=new Map(), folders=new Map(), search=el('targetSearch');
        const apply=el('applyReview');
        const sourceForm=()=>!!configure || !!editing?.pin;
        const chi=el('simChi'),volume=el('simVolume'),speed=el('simSpeed');
        const down=el('simDown'),curve=el('responseCurve'),peak=el('responsePeak');
        const channels=['responseA','responseB','responseD'];
        let plan=null,selectedEntry=null,job=null,result=null,channel=0,motion='line',due=0;
        function setMotion(value){
            motion=value;
            el('simDrawn').hidden=!selectedEntry?.selection.track;
            el('simDrawn').setAttribute('aria-pressed',String(value==='drawn'));
            el('simLine').setAttribute('aria-pressed',String(value==='line'));
            el('simWander').setAttribute('aria-pressed',String(value==='wander'));
        }
        // Retain motion controls when a simulation loses its visual model.
        const motionCategory=kind=>kind?catalog[kind]?.category:
            (selectedEntry?.selection.kind===''?selectedEntry.selection.motionCategory:undefined);
        function parameters(){
            const components=moments.map(input=>input.value===''?null:Number(input.value));
            return {kind:selectedKind,depth:depth.value===''?null:Number(depth.value),
                momentNED:components.every(v=>v===null)?null:components,
                yaw:yaw.value===''?null:Number(yaw.value),
                ...(sourceForm()?{chi:Number(chi.value),volume:Number(volume.value),motionCategory:motionCategory(selectedKind),
                    speed:speed.disabled?0:Number(speed.value),motion:speed.disabled?'line':motion,
                    ...(motion==='drawn' && !speed.disabled?{track:selectedEntry.selection.track,shuttle:selectedEntry.selection.shuttle}:{}),
                    downSpeed:down.disabled?0:Number(down.value)}:{})};
        }
        function paint(){
            const c=curve.getContext('2d'),w=curve.width,h=curve.height;
            c.clearRect(0,0,w,h);
            channels.forEach((name,i)=>el(name).setAttribute('aria-pressed',String(i===channel)));
            if(!result){peak.textContent=job?'…':'—';return;}
            const v=result.values[channel];
            let k=0;
            for(let i=1;i<v.length;i++)if(Math.abs(v[i])>Math.abs(v[k]))k=i;
            const value=v[k],a=Math.abs(value);
            peak.textContent='峰值 '+(result.approximate?'≈ ':'')+(value>0?'+':'')+value.toFixed(a>0 && a<.1?3:2)+' nT';
            const x=i=>10+i*(w-20)/Math.max(1,v.length-1);
            const y=b=>h/2-b*(h/2-11)/(a||1);
            c.lineWidth=2;c.strokeStyle='#c1d8df';
            c.beginPath();c.moveTo(0,h/2);c.lineTo(w,h/2);c.stroke();
            c.strokeStyle='#008b82';c.lineWidth=3;c.lineJoin='round';c.beginPath();
            v.forEach((b,i)=>c.lineTo(x(i),y(b)));c.stroke();
            c.fillStyle='#e48e26';c.beginPath();c.arc(x(k),y(value),6,0,Math.PI*2);c.fill();
        }
        function schedule(){
            if(!plan || !selectedEntry || !sourceForm())return;
            const selection=parameters();
            result=job=null;
            if(global.MagTwinTargets.validSource(selection) && chi.value!=='' && volume.value!==''){
                job=global.MagTwinMarine.response(T,plan,{...selectedEntry,selection});
                due=performance.now()+100;
            }
            paint();
        }
        channels.forEach((name,i)=>el(name).onclick=()=>{channel=i;paint();});
        el('simDrawn').onclick=()=>{setMotion('drawn');schedule();};
        el('simLine').onclick=()=>{setMotion('line');schedule();};
        el('simWander').onclick=()=>{setMotion('wander');schedule();};
        for(const input of [depth,...moments,yaw,chi,volume,speed,down])input.oninput=schedule;
        async function selectKind(kind){
            const token=++epoch, info=catalog[kind];
            const datum=k=>isSurface(k)?'船底深度':k==='wreck'?'残骸底深':isSubmersible(k)?'中心深度':'估计深度';
            if(datum(selectedKind)!==datum(kind))depth.value='';
            const sub=sourceForm() && isSubmersible(kind,motionCategory(kind));
            const canMove=sourceForm() && (isSurface(kind,motionCategory(kind)) || sub);
            el('motionTypeField').hidden=el('motionField').hidden=speed.disabled=!canMove;
            el('verticalField').hidden=down.disabled=!sub;
            if(!sub)down.value=0;
            if(!canMove){speed.value=0;setMotion('line');}
            if(configure && kind && !isSurface(kind) && depth.value===''){
                depth.value=isSubmersible(kind)?20:kind==='wreck'?40:8;
            }
            selectedKind=kind;
            schedule();
            el('depthTitle').textContent=datum(kind)+' · m';
            depth.placeholder=isSurface(kind)?'默认浮于水面':sourceForm()||editing?.tracked?'海面 0 m':'未知';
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
        function syncChoices(){
            for(const [kind,button] of buttons){
                if(catalog[kind])continue;
                button.remove();
                buttons.delete(kind);
            }
            for(const [key,record] of records){
                if(!detachMissing(record))continue;
                pool.release(record.mesh);
                record.mesh=null;
                if(record.item.pin)detachMissing(key.userData.entry.selection);
            }
            if(!catalog[selectedKind]){
                if(editing || configure){
                    detachMissing(selectedEntry?.selection);
                    selectKind('');
                    el('inspect').disabled=!records.get(editing?.key)?.mesh;
                }else selectedKind='';
            }
            for(const [key,info] of Object.entries(catalog)){
                if(buttons.has(key)){
                    if(info.imported)buttons.get(key).title=buttons.get(key).textContent=info.title;
                    continue;
                }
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
            if(editing || configure)el('modelName').textContent=catalog[selectedKind].title;
            for(const [key,button] of buttons)button.setAttribute('aria-pressed',String(key===selectedKind));
            filter();
        }
        syncChoices();
        global.addEventListener?.('maglab-models',syncChoices);
        function filter(){
            const normalize=s=>s.toLowerCase().replace(/[ ._-]/g,'');
            const query=normalize(search.value || '');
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
            configure=null;
            selectedEntry=plan=job=result=null;
            preview.clear();
            panel.hidden=true;
            el('applyReview').disabled=false;
        }
        function reset(){
            latestState=activeDemo=null;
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
                obf:item.obf,measurement:item.measurement,channel:item.channel,value:item.value,kind:record?.kind||null,depth:record?.depth,
                modelName:catalog[record?.kind]?.imported?catalog[record.kind].title:undefined,
                momentNED:record?.momentNED,yaw:record?.yaw}));
        }
        function candidate(d){
            return {key:d,x:d.x,y:d.y,location:d,candidate:true,demo:!!latestState?.demo,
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
                if(q.x===undefined || q.recorded===false)continue;
                const ll=latestState.demo?latestState.demo.coordinates({x:q.lon,y:q.lat}):q;
                if(!(ll.lon>=west && ll.lon<=east && ll.lat>=south && ll.lat<=north))continue;
                const delta=Math.abs(s.deviation(q));
                if(delta>amplitude){best=q;amplitude=delta;}
            }
            const ll=best && latestState.demo?latestState.demo.coordinates({x:best.lon,y:best.lat}):best;
            return best && {lon:ll.lon,lat:ll.lat,seq:best.seq,ms:best.ms,channel:s.label,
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
            if(item.pin){plan=activeDemo.plan;selectedEntry=item.key.userData.entry;}
            showForm(item,records.get(item.key));
        }
        function configureTarget(location,selection,commit,id,draft,entry){
            close();
            plan=draft;selectedEntry=entry;
            configure=commit;
            showForm({key:{},location,text:id},selection);
        }
        function updateObservation(item){
            const {lat,lon}=item.location;
            const text=item.text+'\n纬度 '+lat.toFixed(6)+'°  ·  经度 '+lon.toFixed(6)+'°';
            if(el('observation').textContent!==text)el('observation').textContent=text;
        }
        function showForm(item,record){
            const source=sourceForm();
            el('reviewTitle').textContent=source?'仿真目标':item.tracked?'MC-JRE · 目标判读':'磁异常判读';
            el('sourcePhysics').hidden=chi.disabled=volume.disabled=!source;
            el('momentTitle').textContent=(source?'剩磁矩':'磁矩')+' · A·m²';
            chi.value=record?.chi??0;
            volume.value=record?.volume??1;
            speed.value=record?.speed??0;
            down.value=record?.downSpeed??0;
            setMotion(record?.motion??'line');
            el('response').hidden=!plan || !source;
            if(source && plan)el('responseAltitude').textContent=plan.altitude+' m';
            el('applyReview').textContent=source?'应用目标':'应用判断';
            el('inspect').hidden=el('undoReview').hidden=!!configure;
            el('observation').title=item.key.data||item.file||'';
            updateObservation(item);
            depth.value='';
            selectKind(record?.kind??'');
            search.value='';
            filter();
            if(record?.depth!=null)depth.value=record.depth;
            moments.forEach((input,i)=>input.value=record?.momentNED?.[i]??'');
            yaw.value=record?.yaw??'';
            schedule();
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
            if((!editing && !configure)||apply.disabled)return;
            const selection=parameters();
            const {kind,depth:z,momentNED,yaw:heading}=selection;
            if(momentNED && !momentNED.every(Number.isFinite)){
                message.textContent='请填写北、东、下三分量，或全部留空';
                return;
            }
            if(!global.MagTwinTargets.validSelection(selection)){
                message.textContent='请检查深度、磁矩和方向的数值范围';
                return;
            }
            if(sourceForm()){
                if(selection.downSpeed && !(z>0 && z<=120)){
                    message.textContent='下潜起始深度需在 0 至 120 m 之间';return;
                }
                if(!global.MagTwinTargets.validSource(selection)){
                    message.textContent='请检查磁矩、磁化率、体积或速度';return;
                }
            }
            const value=sourceForm()||kind||momentNED||z!==null||heading!==null?selection:null;
            if(configure){
                configure(value);
                close();
                return;
            }
            const key=editing.key;
            if(!records.has(key) && records.size>=32){message.textContent='最多保留 32 条标注，请先撤销旧标注';return;}
            if(editing.pin){
                activeDemo.editTarget(key,selection);
                editing=demoItem(activeDemo,key);
            }
            const tracked=editing.tracked;
            const mesh=install(editing,value);
            archive(editing,records.has(key)?'confirm':'remove',records.get(key));
            close();
            if(mesh && !tracked)focus(mesh);
        };
        function install(item,selection){
            const {kind,depth:z,yaw:heading}=selection||{};
            const mesh=kind && (item.tracked||isSurface(kind)||z!==null)?pool.acquire(kind):null;
            if(mesh){
                global.MagTwinTargets.position(mesh,item,item.tracked && !isSurface(kind)?z??0:z,heading??item.heading);
                mesh.visible=!item.pin||latestState.settings.target;
                group.add(mesh);
            }
            remove(item.key);
            if(selection)records.set(item.key,{...selection,mesh,item});
            return mesh;
        }
        function demoItem(demo,pin){
            const p=pin.position;
            return {key:pin,pin:true,demo:true,x:p.x,y:p.y,location:demo.coordinates(p),
                text:'仿真 · '+pin.userData.label};
        }
        async function restoreTarget(demo,pin){
            const {selection}=pin.userData.entry;
            detachMissing(selection);
            const item=demoItem(demo,pin);
            const entry={...selection,item,mesh:null};
            records.set(pin,entry);
            try{
                const loading=selection.kind && global.MagTwinTargets.load(selection.kind);
                if(loading)await loading;
                if(activeDemo===demo && records.get(pin)===entry)install(item,selection);
            }catch(error){
                if(entry.kind && activeDemo===demo && records.get(pin)===entry)el('status').textContent='模型加载失败，请重新选择';
            }
        }
        function inspectTarget(){
            const mesh=records.get(activeDemo?.target)?.mesh;
            if(!mesh || !mesh.visible || !group.visible)return false;
            focus(mesh);
            return true;
        }
        el('inspect').onclick=()=>{const q=records.get(editing?.key)?.mesh;if(q){close();focus(q);}};
        el('undoReview').onclick=()=>{
            if(editing){
                if(editing.pin)activeDemo.editTarget(editing.key,{
                    kind:'',depth:null,momentNED:null,yaw:null,chi:0,volume:1,speed:0
                });
                archive(editing,'remove');remove(editing.key);
            }
            close();
        };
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
            if(activeDemo!==demo){
                activeDemo=demo;
                if(demo)for(const pin of demo.targets)restoreTarget(demo,pin);
            }
            // Expire picks and models when their original sample leaves the bounded history.
            const valid=key=>state.tracked?.key===key || demo?.targets.includes(key) || state.fixes.includes(key) || (key && key.ms>=survey.history[0]?.ms && key.ms<=survey.latest.ms &&
                survey.history.includes(key));
            if(editing && !valid(editing.key))close();
            if(editing?.tracked)updateObservation(editing);
            for(const key of records.keys())if(!valid(key))remove(key);
            for(const [key,r] of records){
                if(!r.mesh)continue;
                r.mesh.visible=!r.item.pin || state.settings.target;
                if(r.item.tracked){
                    const depth=isSurface(r.kind)?r.depth:r.depth??0;
                    global.MagTwinTargets.position(r.mesh,r.item,depth,r.yaw??r.item.heading);
                }else if(r.item.pin){
                    const pose=key.userData.source;
                    global.MagTwinTargets.position(r.mesh,key.position,isSubmersible(r.kind)?-pose.z:r.depth,pose.heading);
                }
            }
        }
        function draw(state,project,c,peaks) {
            const {survey,demo,settings:o}=state;
            function isClose(mesh){
                const range=Math.max(mesh.geometry.boundingSphere.radius*5,2.5);
                return state.distance<range && centerOf(mesh).distanceTo(state.center)<.4;
            }
            function add(item,record,automatic=false) {
                if(editing && editing.key!==item.key)return;
                const pos=record?.mesh && !item.tracked?centerOf(record.mesh):{x:item.x,y:item.y,z:.12};
                const point=project(pos);
                if(!point)return;
                const [x,y]=point;
                const nearby=(dx,dy)=>candidates.some(q=>Math.abs(x-q.point[0])<dx && Math.abs(y-q.point[1])<dy);
                if(automatic && nearby(26,26))return;
                const label=!nearby(item.candidate?90:55,24);
                candidates.push({point,item});
                const id=item.tracked?'MC-JRE':item.candidate?'YOLO '+item.key.label:item.pin?item.key.userData.label:
                    (item.obf?'OBF #':'#')+String(item.number??item.key.seq).padStart(2,'0');
                const name=record?.kind ? catalog[record.kind].title : '';
                const chars=Array.from(name);
                const title=name?id+' · '+(chars.length>10?chars.slice(0,9).join('')+'…':name):id;
                const highlighted=item.key===state.hoverPeak || editing?.key===item.key;
                const color=highlighted?'#fff':item.pin?sourceColor(item.key.userData.entry.selection):colorFor(item);
                const inspecting=record?.mesh && state.camera.position.distanceTo(pos)<3;
                const hullView=record?.mesh && isClose(record.mesh);
                c.strokeStyle=c.fillStyle=color;
                if(item.pin){
                    sourceMarker(c,x,y,color,inspecting?22:9,highlighted,!!record?.mesh);
                }else if(!item.tracked){
                    marker(c,x,y,color,inspecting?22:highlighted?11:8,!!record?.mesh);
                }
                if(label && o.objects && y>140 && y<innerHeight-76){
                    // Keep the label beside a close-up model, clear of the central pitch ladder.
                    const dx=inspecting?Math.max(60,innerHeight*.095):11;
                    if(item.tracked){
                        global.MagTwinTrack.caption(c,x,hullView?Math.max(165,y-innerHeight*.21):y,
                            title,item.speed,state.trackGuide,dx);
                        return;
                    }
                    const left=x>innerWidth-145;
                    c.textAlign=left?'right':'left';
                    const labelY=hullView?Math.max(150,y-innerHeight*.21):y+(inspecting?4:-12);
                    c.fillText(title,x+(left?-dx:dx),labelY);
                    c.textAlign='left';
                }
            }
            if(state.tracked)add(state.tracked,records.get(state.tracked.key));
            for(const r of records.values())if(!r.item.pin && !r.item.tracked)add(r.item,r);
            if(o.candidateLayer && !editing){
                for(const d of state.fixes)if(!records.has(d))add(candidate(d),null,true);
            }
            if(demo && o.target) {
                for(const pin of demo.targets)add(demoItem(demo,pin),records.get(pin));
            }
            if(editing && !editing.pin && !editing.tracked && !records.has(editing.key))add(editing);
            const inspectingModel=group.children.some(mesh=>mesh.visible && isClose(mesh));
            if(!inspectingModel && !editing)
                for(const peak of peaks)if(!records.has(peak.point))
                    add(sample(state,peak.point,peak.number,peak),null,true);
        }
        function sample(state,q,number,peak){
            const s=state.survey;
            const label=number?'#'+String(number).padStart(2,'0')+' · 测点 '+q.seq:'#'+q.seq;
            const obf=peak?.obf?{scale:peak.scale,rms:peak.amplitude,ratio:peak.score}:undefined;
            return {key:q,number,obf,x:q.x,y:q.y,demo:!!state.demo,channel:s.label,value:s.value(q),file:state.file,location:state.demo?state.demo.coordinates(q):q,
                text:(state.source==='SITL'?'仿真':state.source)+'  '+label+'  '+s.label+' '+s.value(q).toFixed(2)+' '+state.unit+
                    (obf?'\nOBF  '+obf.scale+' m  ·  RMS '+obf.rms.toFixed(2)+' '+state.unit+'  ·  能量占比 '+Math.round(obf.ratio*100)+'%':
                     '\n相对色标中心偏差  '+(s.value(q)-s.mid).toFixed(2)+' '+state.unit)};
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
            if(job && performance.now()>=due){
                try{
                    const until=performance.now()+2;
                    for(let n=0;n<4 && performance.now()<until;n++){
                        const step=job.next();
                        if(step.done){job=null;result=step.value;paint();break;}
                    }
                }catch(_){job=result=null;paint();}
            }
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
        return {begin,draw,reset,resetDemo,renderPreview,configureTarget,inspectTarget,candidate:d=>open(candidate(d)),syncVisibility,close,pick,editingKey:()=>editing?.key,review:(state,q,number,peak)=>open(sample(state,q,number,peak))};
    }
    global.MagTwinReview={create,marker,colorFor};
})(window);
