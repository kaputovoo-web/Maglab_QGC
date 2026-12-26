// Packaged meshes and validated local triangle data only. A type is never a detection result.
(function (global) {
    'use strict';
    const surface='水面船舶', submerged='水下目标', reference='参考模型';
    const catalog={
        '':         {title:'未知 · 仅标点'},
        ship:       {title:'近海工作船', folder:surface, file:'Coastal_Workboat', draft:2.15, bow:90},
        trawler:    {title:'渔船', folder:surface, file:'Fishing_Trawler', vessel:true},
        container:  {title:'集装箱货轮', folder:surface, file:'Container_Ship', vessel:true},
        destroyer:  {title:'驱逐舰', folder:surface, file:'Destroyer', vessel:true},
        submarine:  {title:'潜艇', folder:submerged, file:'Submarine'},
        wreck:      {title:'沉船', folder:submerged, file:'Shipwreck', vessel:true},
        original:   {title:'450 mm 参考体', folder:reference, file:'Target_450_R60'},
        sphere:     {title:'球体', folder:reference},
        cylinder:   {title:'圆柱体', folder:reference},
        box:        {title:'箱体', folder:reference}
    };
    const pending=new Map();
    global.MagTwinVessels={};
    const importedId=/^user_[a-f0-9]{32}$/;
    const isSubmersible=(kind,fallback)=>kind==='submarine'||(kind?catalog[kind]?.category:fallback)==='underwater';
    const isSurface=(kind,fallback)=>catalog[kind]?.folder===surface||(kind?catalog[kind]?.category:fallback)==='surface';
    // A missing mesh must not invalidate the route or change the simulated magnetic source.
    function detachMissing(s){
        if(!s || typeof s.kind!=='string' || !importedId.test(s.kind) || catalog[s.kind])return false;
        s.kind='';
        // Plans saved before motionCategory was stored can still contain moving sources.
        if(!s.motionCategory){
            if(s.downSpeed)s.motionCategory='underwater';
            else if(s.speed || s.motion==='wander' || s.motion==='drawn')s.motionCategory='surface';
        }
        return true;
    }
    const imports=new Map();
    let serial=0;
    function syncLibrary(rows){
        const present=new Set();
        for(const row of rows){
            if(!importedId.test(row.id)||typeof row.title!=='string' ||
               !['fixed','underwater','surface'].includes(row.category) ||
               !Number.isInteger(row.faces)||row.faces<1||row.faces>120000)continue;
            present.add(row.id);
            const existing=catalog[row.id];
            if(existing)existing.title=row.title;
            else catalog[row.id]={title:row.title,category:row.category,folder:'我的模型',imported:true,
                faces:row.faces,bow:[0,90,180,-90].includes(row.bow)?row.bow:0};
        }
        for(const [kind,info] of Object.entries(catalog)){
            if(!info.imported || present.has(kind))continue;
            imports.get(kind)?.done(false);
            delete catalog[kind];
        }
        global.dispatchEvent(new Event('maglab-models'));
    }
    // Only request IDs in the native catalogue. No URLs, executable content or paths cross this bridge.
    function requestMesh(kind){
        if(catalog[kind].bytes || catalog[kind].used)return null;
        if(imports.has(kind))return imports.get(kind).promise;
        const state={token:++serial,offset:0,bytes:new Uint8Array(catalog[kind].faces*48)};
        state.promise=new Promise((resolve,reject)=>{
            state.done=ok=>{
                clearTimeout(state.timer);
                imports.delete(kind);
                if(!ok){reject(Error('本地模型读取失败'));return;}
                catalog[kind].bytes=state.bytes;
                // A cancelled preview may have no consumer.
                const bytes=state.bytes;
                setTimeout(()=>{if(catalog[kind]?.bytes===bytes)delete catalog[kind].bytes;},1000);
                resolve();
            };
        });
        imports.set(kind,state);
        state.timer=setTimeout(()=>state.done(false),30000);
        console.info('MAGTWIN_MODEL:'+kind+':'+state.token+':0');
        return state.promise;
    }
    function receiveMesh(kind,token,offset,base64){
        const job=imports.get(kind);
        if(!job || token!==job.token || job.offset!==offset)return;
        try{
            const data=atob(base64);
            if(!data.length || data.length!==Math.min(98304,job.bytes.length-offset))return job.done(false);
            for(let i=0;i<data.length;i++)job.bytes[offset+i]=data.charCodeAt(i);
            job.offset+=data.length;
            if(job.offset===job.bytes.length)job.done(true);
            else console.info('MAGTWIN_MODEL:'+kind+':'+token+':'+job.offset);
        }catch(_){job.done(false);}
    }
    function importedMesh(T,info){
        const view=new DataView(info.bytes.buffer);
        const p=new Float32Array(info.faces*9), colors=new Uint8Array(p.length);
        for(let i=0;i<info.faces*3;i++)for(let j=0;j<3;j++){
            const v=view.getFloat32(16*i+4*j,true);
            if(!Number.isFinite(v)||Math.abs(v)>5000)throw Error('无效的模型顶点');
            p[i*3+j]=v;
            colors[i*3+j]=view.getUint8(16*i+12+j);
        }
        const geometry=new T.BufferGeometry();
        geometry.setAttribute('position',new T.BufferAttribute(p,3));
        geometry.setAttribute('color',new T.BufferAttribute(colors,3,true));
        geometry.computeVertexNormals();
        info.used=true;
        delete info.bytes;
        return new T.Mesh(geometry,new T.MeshPhongMaterial({vertexColors:true,shininess:14,side:T.DoubleSide}));
    }
    function load(kind){
        const info=catalog[kind];
        if(info.imported)return requestMesh(kind);
        const file=info.vessel?info.file:(kind==='ship'||kind==='original')?'MagTwinSceneData':null;
        if(!file)return null;
        const ready=()=>info.vessel?global.MagTwinVessels[file]:global.MagTwinSceneData;
        if(ready())return null;
        if(!pending.has(file))pending.set(file,new Promise((resolve,reject)=>{
            const script=document.createElement('script');
            script.src=file+'.js';
            script.onload=script.onerror=()=>{
                script.remove();
                pending.delete(file);
                if(ready())resolve();
                else reject(Error('未能加载本地模型 · '+file));
            };
            document.head.appendChild(script);
        }));
        return pending.get(file);
    }
    function submarineMesh(T){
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
        return mesh;
    }
    function make(T,kind){
        const info=catalog[kind];
        if(info.imported)return importedMesh(T,info);
        if(info.vessel){
            const geometry=global.MagTwinModels.geometry(T,global.MagTwinVessels[info.file]);
            const mesh=new T.Mesh(geometry,new T.MeshPhongMaterial({vertexColors:true,shininess:13,side:T.DoubleSide}));
            mesh.name='Interpreted_'+info.file;
            // Nominal seabed and waterline are display datums, not measured depths.
            if(kind==='wreck')mesh.material.fog=false;
            return mesh;
        }
        if(kind==='submarine')return submarineMesh(T);
        if(kind==='ship'||kind==='original'){
            const mesh=global.MagTwinModels.createDemoMesh(T,kind==='ship'?'S':'X');
            if(kind==='ship')mesh.name='Interpreted_Workboat';
            return mesh;
        }
        const geometry=kind==='sphere'?new T.SphereGeometry(.22,24,16):
            kind==='cylinder'?new T.CylinderGeometry(.13,.13,.66,24):new T.BoxGeometry(.4,.54,.28);
        return new T.Mesh(geometry,new T.MeshPhongMaterial({color:0xf6b64a,shininess:30}));
    }
    // A preview and any number of confirmed marks share one GPU allocation per model.
    function create(T){
        const models=new Map();
        function acquire(kind){
            if(!models.has(kind)){
                const mesh=make(T,kind);
                mesh.geometry.computeBoundingBox();
                mesh.geometry.computeBoundingSphere();
                mesh.userData.kind=kind;
                models.set(kind,{mesh,users:0});
            }
            const entry=models.get(kind);
            ++entry.users;
            return entry.mesh.clone();
        }
        function release(mesh){
            if(!mesh)return;
            mesh.removeFromParent();
            const kind=mesh.userData.kind, entry=models.get(kind);
            if(--entry.users===0){
                mesh.geometry.dispose();
                mesh.material.dispose();
                models.delete(kind);
                if(catalog[kind]?.imported){
                    delete catalog[kind].used;
                    delete catalog[kind].bytes;
                }
            }
        }
        return {acquire,release};
    }
    function position(mesh,point,depth,heading){
        const info=catalog[mesh.userData.kind];
        // Old workboat origin = keel, new Blender surface exports = waterline.
        const waterline=info.folder===surface && info.vessel;
        const draft=waterline?-mesh.geometry.boundingBox.min.z:info.draft;
        // Imported meshes are centred. Keep one quarter of the hull below water by default.
        const halfHeight=-mesh.geometry.boundingBox.min.z;
        const z=info.imported ? (isSurface(mesh.userData.kind)?halfHeight-(depth??halfHeight*.5):-(depth??0))
            :(waterline?draft:0)-(depth??draft);
        mesh.position.set(point.x,point.y,z);
        mesh.rotation.z=((info.bow||0)-(heading??0))*Math.PI/180;
        mesh.userData.interpretation=true;
    }
    function validSelection({kind,depth,yaw,momentNED}){
        return typeof kind==='string' && Object.hasOwn(catalog,kind) &&
            (depth===null || (Number.isFinite(depth) && depth>0 && depth<=10000)) &&
            (yaw===null || (Number.isFinite(yaw) && yaw>=0 && yaw<360)) &&
            (momentNED===null || (Array.isArray(momentNED) && momentNED.length===3 && momentNED.every(Number.isFinite)));
    }
    // Offsets in metres relative to this target, with an implicit (0,0) start.
    function validTrack(track){
        if(!Array.isArray(track) || !track.length || track.length>256)return false;
        let x=0,y=0;
        for(const p of track){
            if(!Array.isArray(p) || p.length!==2 || !p.every(n=>Number.isFinite(n) && Math.abs(n)<=10000) ||
                Math.hypot(p[0]-x,p[1]-y)<.01)return false;
            [x,y]=p;
        }
        return true;
    }
    function validSource(s){
        if(!s || !validSelection(s))return false;
        const sub=isSubmersible(s.kind,s.motionCategory), mobile=sub || isSurface(s.kind,s.motionCategory);
        const down=s.downSpeed??0;
        return Number.isFinite(down) && Math.abs(down)<=10 && (!down || (sub && s.depth>0 && s.depth<=120)) &&
            (s.motion===undefined || s.motion==='line' || (mobile && s.motion==='wander') ||
                (mobile && s.motion==='drawn' && validTrack(s.track) && typeof s.shuttle==='boolean')) &&
            Number.isFinite(s.chi) && s.chi>=-1 && s.chi<=10000 &&
            Number.isFinite(s.volume) && s.volume>0 && s.volume<=1e6 &&
            Number.isFinite(s.speed) && s.speed>=0 && s.speed<=40 && (!s.speed || mobile) &&
            (!s.momentNED || s.momentNED.every(v=>Math.abs(v)<=1e10));
    }
    // Ground truth: an open, segmented reticle, distinct from the detection
    // diamonds. Leave the model visible through the centre when inspecting it.
    function sourceColor(selection){
        return isSurface(selection.kind,selection.motionCategory)?'#8effda':'#ffbd73';
    }
    function sourceMarker(c,x,y,color,r,selected=false,open=false){
        c.save();
        c.lineCap='round';
        c.beginPath();
        for(let i=0;i<4;i++){
            const a=i*Math.PI/2;
            c.moveTo(x+Math.cos(a+.27)*r,y+Math.sin(a+.27)*r);
            c.arc(x,y,r,a+.27,a+Math.PI/2-.27);
        }
        if(selected){
            c.moveTo(x+r+4,y);
            c.arc(x,y,r+4,0,2*Math.PI);
        }
        c.lineWidth=4.5;c.strokeStyle='#05263b';c.stroke();
        c.lineWidth=2;c.strokeStyle=selected?'#fff':color;c.stroke();
        if(!open){
            c.beginPath();c.arc(x,y,r*.37,0,Math.PI*2);
            c.strokeStyle='#05263b';c.stroke();
            c.fillStyle=color;c.fill();
        }
        c.restore();
    }
    global.MagTwinTargets={catalog,sourceMarker,sourceColor,load,create,position,validSelection,validSource,isSurface,isSubmersible,detachMissing,syncLibrary,receiveMesh};
})(window);
