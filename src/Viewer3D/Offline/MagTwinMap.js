// A local chart and world-anchored annotations, all using the same ENU and camera.
(function (global) {
    'use strict';
    function create(T,scene,el,api) {
        const tracking=global.MagTwinTrack.create(el('trackStatus'));
        const review=global.MagTwinReview.create(T,scene,el,api.inspect);
        let current=null;
        const chart=el('chart'), canvas=el('overlay'), tag=el('reading');
        const group=new T.Group();
        group.name='SurveyGuides';
        scene.add(group);
        const track=[];
        const path=new T.LineSegments(new T.BufferGeometry(),new T.LineBasicMaterial({
            color:0xeafbff,transparent:true,opacity:.86,depthWrite:false
        }));
        const positions=new T.BufferAttribute(new Float32Array(16384*6),3).setUsage(T.DynamicDrawUsage);
        path.geometry.setAttribute('position',positions);
        path.geometry.setDrawRange(0,0);
        path.frustumCulled=false;
        path.renderOrder=9;
        group.add(path);
        const ray=new T.Line(new T.BufferGeometry().setFromPoints([new T.Vector3(),new T.Vector3()]),
            new T.LineDashedMaterial({color:0x65edef,dashSize:.38,gapSize:.26,transparent:true,opacity:.8}));
        ray.geometry.setAttribute('lineDistance',new T.BufferAttribute(new Float32Array(2),1));
        ray.frustumCulled=false;
        group.add(ray);
        const ring=new T.Mesh(new T.RingGeometry(.44,.49,40),new T.MeshBasicMaterial({
            color:0x60fff3,side:T.DoubleSide,transparent:true,opacity:.86,depthWrite:false
        }));
        ring.renderOrder=6;
        group.add(ring);
        let radius=65, selected=null, lastMs=null, lastDraw=-Infinity, next=0;
        let signalPeaks=[],hoverPeak=null;
        const detector=global.MagTwinSignal.detector();
        let peakIds=new WeakMap(), nextPeak=1;
        let picks=[], geography=[], chartCenter=null;
        let overlay=null, fixes=[], corners=[], evidence={}, cursor=0;
        function valid(lon,lat) {
            return Number.isFinite(lon) && Number.isFinite(lat) && Math.abs(lon)<=180 && Math.abs(lat)<=90;
        }
        function setEvidence(packet){
            const previous=evidence;
            evidence=packet;
            if(previous.image!==packet.image && overlay){
                overlay.removeFromParent();
                overlay.material.map.dispose();
                overlay.material.dispose();
                overlay.geometry.dispose();
                overlay=null;
            }
            corners=(packet.corners||[]).filter(p=>valid(...p));
            if(packet.image && corners.length===4 && !overlay){
                const map=new T.TextureLoader().load('data:image/jpeg;base64,'+packet.image);
                map.encoding=T.sRGBEncoding;
                overlay=new T.Mesh(new T.PlaneGeometry(1,1),new T.MeshBasicMaterial({
                    map,transparent:true,opacity:.84,depthWrite:false,side:T.DoubleSide
                }));
                overlay.name='PhotoOverlay';
                overlay.visible=false;
                overlay.renderOrder=5;
                overlay.frustumCulled=false;
                group.add(overlay);
            }
            if(previous.replayToken!==packet.replayToken || previous.data!==packet.data || JSON.stringify(previous.detections)!==JSON.stringify(packet.detections)){
                cursor=0;
                fixes=(packet.detections||[]).filter(d=>valid(d.centerLon,d.centerLat)).map((d,i)=>({
                    lon:d.centerLon,lat:d.centerLat,id:d.index,confidence:d.confidence,
                    bounds:valid(d.firstLon,d.firstLat) && valid(d.secondLon,d.secondLat)
                        ? [Math.min(d.firstLon,d.secondLon), Math.min(d.firstLat,d.secondLat),
                           Math.max(d.firstLon,d.secondLon), Math.max(d.firstLat,d.secondLat)] : null,
                    label:'#'+String(d.index??i+1).padStart(2,'0'),data:packet.data
                }));
            }
        }
        function projectEvidence(state) {
            const replay=api.player();
            const matches=replay?.token ? replay.token===evidence.replayToken : replay?.file && replay.file===evidence.data;
            const enabled=state.demo ? state.demo.ended && state.demo.token===evidence.simToken :
                !evidence.simToken && (!replay || matches);
            const project=state.demo?.project||replay?.project||api.project;
            state.fixes=enabled && (!replay || replay.ended)?fixes:[];
            state.matchSurvey=enabled && (state.demo || replay || evidence.matchesSurvey);
            state.corners=enabled?corners.map(([lon,lat])=>project(lon,lat,.16)):[];
            for(const point of state.fixes) {
                const p=project(point.lon,point.lat,.18);
                point.x=p.x;point.y=p.y;
            }
            if(!overlay)return;
            overlay.visible=!!enabled && state.settings.photoLayer && state.settings.style!=='natural';
            if(!overlay.visible)return;
            const attr=overlay.geometry.attributes.position;
            for(const [i,k] of [0,1,3,2].entries()){
                const p=state.corners[k];
                attr.setXYZ(i,p.x,p.y,p.z);
            }
            attr.needsUpdate=true;
        }
        function focusEvidence(single,index){
            if(!current || (current.demo && !current.demo.ended))return false;
            const points=[...current.corners,...current.fixes];
            if(!points.length)return false;
            if(single){
                if(!current.fixes.length)return false;
                const d=current.fixes[index??(cursor++%current.fixes.length)];
                if(!d)return false;
                api.showArea(new T.Vector3(d.x,d.y,0),20);
                review.candidate(d);
            }else{
                const bounds=new T.Box3();
                for(const p of points)bounds.expandByPoint(new T.Vector3(p.x,p.y,0));
                api.showArea(bounds.getCenter(new T.Vector3()),bounds.getSize(new T.Vector3()).length()/2);
            }
            return true;
        }
        function bindChart(unfollow) {
            function drag(handle,resize){
                let origin=null;
                handle.addEventListener('pointerdown',e=>{
                    if(e.button!==0 || origin || (!resize && !chartCenter))return;
                    e.preventDefault();
                    handle.setPointerCapture(e.pointerId);
                    origin={id:e.pointerId,x:e.clientX,y:e.clientY,center:chartCenter?.clone(),
                        width:chart.getBoundingClientRect().width*(global.visualViewport?.scale||1)};
                });
                handle.addEventListener('pointermove',e=>{
                    if(e.pointerId!==origin?.id)return;
                    const factor=global.visualViewport?.scale||1;
                    const dx=(e.clientX-origin.x)*factor,dy=(e.clientY-origin.y)*factor;
                    if(!origin.moved && Math.hypot(dx,dy)<3)return;
                    if(resize){
                        const w=origin.width+(Math.abs(dx)>Math.abs(dy)?dx:-dy*chart.width/chart.height);
                        el('mini').style.setProperty('--chart-width',Math.max(188,Math.min(innerWidth*.6,w+8))+'px');
                    }else{
                        if(!origin.moved)unfollow();
                        chartCenter=origin.center.clone();
                        chartCenter.x-=dx*2*radius/origin.width;
                        chartCenter.y+=dy*2*radius/origin.width;
                    }
                    origin.moved=true;
                    lastDraw=-Infinity;
                });
                for(const event of ['pointerup','pointercancel','lostpointercapture'])
                    handle.addEventListener(event,e=>{if(e.pointerId===origin?.id)origin=null;});
            }
            drag(chart,false);
            drag(el('resizeChart'),true);
            chart.addEventListener('wheel',e=>{
                e.preventDefault();
                zoom(Math.exp(Math.max(-1,Math.min(1,e.deltaY*.002))));
            },{passive:false});
            chart.addEventListener('dblclick',()=>api.camera(api.mode()==='top'?'follow':'top'));
            el('resizeChart').addEventListener('dblclick',()=>el('mini').style.removeProperty('--chart-width'));
        }
        function zoom(f){radius=Math.max(12,Math.min(50000,radius*f));lastDraw=-Infinity;}
        function reset(){
            detector.reset();
            tracking.reset();
            signalPeaks=[];hoverPeak=null;
            review.reset();
            current=null;
            track.length=0;
            path.geometry.setDrawRange(0,0);
            selected=lastMs=chartCenter=null;
            next=0;
            peakIds=new WeakMap();
            nextPeak=1;
            picks=[];
            lastDraw=-Infinity;
            tag.hidden=true;
            ring.visible=ray.visible=false;
        }
        function addTrack(p,ms) {
            const prev=track.at(-1);
            if (prev && ms-prev.t<100) return;
            if(prev && prev.distanceToSquared(p)<.01) {prev.t=ms;return;}
            const q=new T.Vector3().copy(p);
            q.t=ms;
            q.gap=!prev || ms-prev.t>2000 || q.distanceToSquared(prev)>2500;
            if(!q.gap) {
                positions.setXYZ(next,prev.x,prev.y,prev.z);
                positions.setXYZ(next+1,p.x,p.y,p.z);
                next=(next+2)%positions.count;
                positions.needsUpdate=true;
                path.geometry.setDrawRange(0,Math.min(positions.count,path.geometry.drawRange.count+2));
            }
            track.push(q);
            if(track.length>16384) track.splice(0,1024);
        }
        function homePin(ctx,x,y,scale,offset) {
            ctx.save();
            ctx.translate(x,y);ctx.scale(scale,scale);
            const cx=offset?24:0, cy=offset?-31:-19;
            ctx.strokeStyle='#ffcf79';ctx.lineWidth=1.8;
            ctx.beginPath();ctx.moveTo(0,0);ctx.lineTo(cx,cy);ctx.stroke();
            ctx.fillStyle='#ffcf79';
            ctx.beginPath();ctx.arc(0,0,3,0,2*Math.PI);ctx.fill();
            ctx.fillStyle='#0b293b';
            ctx.beginPath();ctx.arc(cx,cy,11,0,2*Math.PI);ctx.fill();ctx.stroke();
            ctx.fillStyle='#ffda91';ctx.textAlign='center';ctx.textBaseline='middle';
            ctx.font='bold 14px sans-serif';ctx.fillText('H',cx,cy+.5);
            ctx.restore();
        }
        function mini(ctx,state,peaks) {
            const {subject,survey,route,home,settings:o}=state;
            const w=chart.width,h=chart.height;
            ctx.fillStyle='#07344a';ctx.fillRect(0,0,w,h);
            if(!chartCenter||o.centerMap) chartCenter=(subject?.position || state.center).clone();
            const center=chartCenter;
            const scale=w/(2*radius);
            const x=p=>w/2+(p.x-center.x)*scale, y=p=>h/2-(p.y-center.y)*scale;
            const unit=10**Math.floor(Math.log10(radius*.65));
            const spacing=unit*scale;
            ctx.lineWidth=1;ctx.strokeStyle='#225267';
            ctx.beginPath();
            for(let i=(w/2-center.x*scale)%spacing;i<w;i+=spacing){ctx.moveTo(i,0);ctx.lineTo(i,h);}
            for(let i=(h/2+center.y*scale)%spacing;i<h;i+=spacing){ctx.moveTo(0,i);ctx.lineTo(w,i);}
            ctx.stroke();
            function line(pts,color,size) {
                ctx.beginPath();ctx.strokeStyle=color;ctx.lineWidth=size;
                for(let i=0;i<pts.length;++i){
                    const p=pts[i];
                    if(!i||p.gap)ctx.moveTo(x(p),y(p));else ctx.lineTo(x(p),y(p));
                }
                ctx.stroke();
            }
            if(o.chart && !state.demo && state.source!=='REPLAY') for(const item of geography) line(item,'#a2d4ae',3);
            if(o.style!=='natural' && o.map)survey.drawGrid(ctx,center,scale,w,h);
            if(o.photoLayer && overlay?.visible && state.corners.length===4){
                const [nw,,se]=state.corners;
                if(overlay.material.map.image)ctx.drawImage(overlay.material.map.image,x(nw),y(nw),x(se)-x(nw),y(se)-y(nw));
            }
            if(o.peaks && peaks.length){
                ctx.strokeStyle='#ffc674';ctx.lineWidth=2.5;
                for(const {point:p} of peaks){
                    ctx.beginPath();ctx.arc(x(p),y(p),6,0,Math.PI*2);ctx.stroke();
                }
            }
            if(o.candidateLayer && o.style!=='natural'){
                ctx.fillStyle='#95deff';
                for(const d of state.fixes)ctx.fillRect(x(d)-4,y(d)-4,8,8);
            }
            if(o.route) {
                line(route,'#45dbff',3);
                ctx.fillStyle='#45dbff';
                for(const p of route)if(p.waypoint!==false)ctx.fillRect(x(p)-4,y(p)-4,8,8);
            }
            if(o.track) line(track,'#fff',2);
            ctx.font='bold 20px sans-serif';
            if(state.demo && o.target && o.style!=='natural'){
                for(const pin of state.demo.targets){
                    const {kind,motionCategory}=pin.userData.entry.selection;
                    ctx.strokeStyle=global.MagTwinTargets.isSurface(kind,motionCategory)?'#e4eff9':'#ffb85f';
                    ctx.lineWidth=3;
                    ctx.beginPath();ctx.arc(x(pin.position),y(pin.position),7,0,Math.PI*2);ctx.stroke();
                }
            }
            if(home && o.home)homePin(ctx,x(home),y(home),1.28,true);
            if(subject) {
                ctx.save();
                ctx.translate(x(subject.position),y(subject.position));
                ctx.rotate(state.heading*Math.PI/180);
                ctx.fillStyle='#42e8d1';ctx.strokeStyle='#042335';ctx.lineWidth=3;
                ctx.beginPath();ctx.moveTo(0,-18);ctx.lineTo(13,13);ctx.lineTo(0,7);ctx.lineTo(-13,13);ctx.closePath();
                ctx.stroke();ctx.fill();ctx.restore();
            }
            if(o.style!=='natural')tracking.paint(ctx,q=>[x(q),y(q)],true);
            ctx.fillStyle='#f2f8fc';ctx.fillText('N',w-77,32);
            ctx.fillRect(w-72,38,3,26);
            ctx.fillRect(15,h-17,spacing,3);ctx.fillText(unit+' m',15,h-25);
        }
        function draw(state) {
            const {camera,subject,survey,ms,settings:o,mode,demo,stale}=state;
            if(lastMs!==null && ms<lastMs) reset();
            lastMs=ms;
            current=state;
            projectEvidence(state);
            const measuring=o.style!=='natural';
            if(subject) addTrack(subject.position,ms);
            path.visible=o.track;
            if(selected && (!survey.history.length || selected.seq<survey.history[0].seq || selected.ms>ms)) selected=null;
            const p=selected||survey.latest;
            const located=!!p && p.x!==undefined && (!!selected || !stale);
            ray.visible=ring.visible=!!(located && measuring && o.projection);
            if(ray.visible) {
                const z=0;
                ray.geometry.attributes.position.setXYZ(0,p.x,p.y,p.z);
                ray.geometry.attributes.position.setXYZ(1,p.x,p.y,z);
                ray.geometry.attributes.lineDistance.setX(1,Math.abs(p.z-z));
                for(const attr of Object.values(ray.geometry.attributes)) attr.needsUpdate=true;
                ring.position.set(p.x,p.y,.12);
            }
            if(performance.now()-lastDraw<65) return;
            lastDraw=performance.now();
            const showMini=!el('mini').hidden && !el('mini').classList.contains('small');
            const w=innerWidth,h=innerHeight;
            if(canvas.width!==w||canvas.height!==h){canvas.width=w; canvas.height=h;}
            const c=canvas.getContext('2d');
            c.clearRect(0,0,w,h);
            c.lineWidth=1.25;c.font='bold 12px sans-serif';
            c.shadowColor='#04111d';c.shadowBlur=3;
            const v=new T.Vector3();
            function project(q,z=q.z,clipXY=true) {
                v.set(q.x,q.y,z).project(camera);
                if(Math.abs(v.z)>1 || (clipXY && (Math.abs(v.x)>1 || Math.abs(v.y)>1))) return null;
                return [(v.x+1)*w/2,(1-v.y)*h/2];
            }
            function mark(point,label,color,width=5) {
                if(!point)return;
                const [x,y]=point;
                c.fillStyle=c.strokeStyle=color;
                c.beginPath();c.arc(x,y,width,0,Math.PI*2);c.stroke();
                if(label && y>145 && y<h-95 && x<w-165 && !(Math.abs(y-h*.5)<h*.145 && Math.abs(x-w/2)<w*.26))
                    c.fillText(label,x+10,y-9);
            }
            if(o.chart && !demo && state.source!=='REPLAY') {
                c.strokeStyle='#98d9b9';c.beginPath();
                for(const item of geography) {
                    let newPath=true;
                    for(const node of item) {
                        const point=project(node);
                        if(!point){newPath=true;continue;}
                        if(newPath)c.moveTo(...point);else c.lineTo(...point);
                        newPath=false;
                    }
                }
                c.stroke();
            }
            if(state.home && o.home) {
                const q=project(state.home);
                // At close range the painted H already occupies the center of the deck.
                if(q && !(o.pad && state.parked && state.distance<13)) {
                    const u=subject && project(subject.position);
                    homePin(c,...q,1,!!u && Math.hypot(q[0]-u[0],q[1]-u[1])<32);
                }
            }
            if(subject && o.sensors) {
                const wing=subject.userData.airframe==='Q3000';
                // In live mode these are visual reference marks only. No telemetry geotag is changed.
                const mounts=wing?(demo?.plan.wingMounts||global.MagTwinModels.wingMounts):null;
                const origin=wing && !demo?subject.getObjectByName('Q3000')?.getWorldPosition(new T.Vector3()):null;
                const points=global.MagTwinModels.probes(T,origin||subject.position,subject.quaternion,mounts);
                points.forEach((pt,i)=>mark(project(pt),wing && state.distance<14?String(i+1):'','#91f7f0',3));
            }
            picks=[];
            state.tracked=tracking.update(state);
            review.begin(state);
            if(!measuring){
                if(showMini)mini(chart.getContext('2d'),state,[]);
                tag.hidden=true;return;
            }
            const samples=survey.history, stride=Math.max(1,Math.ceil(samples.length/3000));
            // One candidate per contiguous excursion. A threshold crossing only proposes
            // a measurement for review. Never infer an object or a depth from its amplitude.
            const detecting=o.detectorEnabled && o.peaks, obf=o.detector==='obf';
            signalPeaks=obf && detecting?detector.update(survey,o):[];
            state.hoverPeak=hoverPeak;
            const peaks=obf?signalPeaks:[];
            let peak=null, amplitude=0, number=0;
            function finishPeak(){
                if(!peak)return;
                if(!number)number=nextPeak++;
                peakIds.set(peak,number);
                let i=0;
                while(i<peaks.length && peaks[i].amplitude>=Math.abs(amplitude))i++;
                if(i<16){
                    peaks.splice(i,0,{point:peak,amplitude:Math.abs(amplitude),number});
                    if(peaks.length>16)peaks.pop();
                }
                peak=null;
                number=0;
                amplitude=0;
            }
            for(let i=0;i<samples.length;++i) {
                const q=samples[i];
                if(q.x===undefined){finishPeak();continue;}
                if(i%stride===0){
                    const point=project(q,mode==='top'||mode==='under' ? .12 : survey.height(q));
                    if(point)picks.push({point,q});
                }
                if(!detecting || obf)continue;
                const d=survey.deviation(q);
                if(q.gap || d*amplitude<0 || Math.abs(d)<=o.threshold)finishPeak();
                if(Math.abs(d)>o.threshold){
                    // Keep a contiguous event's number when a later sample becomes its peak.
                    if(!number)number=peakIds.get(q)||0;
                    if(Math.abs(d)>Math.abs(amplitude)){peak=q;amplitude=d;}
                }
            }
            finishPeak();
            if(showMini)mini(chart.getContext('2d'),state,peaks);
            // Canvas clips segments crossing the viewport even if both endpoints are offscreen.
            state.trackGuide=tracking.paint(c,q=>project(q,.12,false),false);
            review.draw(state,project,c,peaks);
            tag.hidden=true;
            if(!located||!o.reading) return;
            const point=project(p);
            if(!point)return;
            const [x,y]=point;
            const room=w>1000?185:150;
            const boat=demo?.target && o.target?project(demo.target.position):null;
            const left=x>w*.59 || (boat && boat[0]>x && boat[0]-x<w*.43 && x>room+w*.2);
            let tx=Math.max(68,Math.min(w-room-80,x+(left?-room-Math.max(52,w*.108):Math.max(52,w*.108))));
            let ty=Math.min(h-184,Math.max(152,y-15));
            if(Math.abs(ty-h/2)<h*.145+45 && tx<w*.76 && tx+room>w*.24)
                ty=y>h*.49?h*.65:Math.max(138,h*.33-74);
            if(ty<h*.5 && ty<178)ty=h*.67;
            if(ty>h*.5 && h>=680)ty=Math.max(ty,h*.67);
            if(mode==='overview' && !selected && h>=680)ty=Math.max(174,h*.245);
            // Keep the annotation clear of the camera dock and local chart.
            if(ty+90>h-state.dockHeight && tx+room>w-state.dockWidth)
                tx=Math.max(8,w-state.dockWidth-room-10);
            if(ty+90>h-48-el('mini').offsetHeight)
                tx=Math.max(tx,el('mini').offsetWidth+20);
            const scope=el('signal');
            if(!scope.hidden && ty+76>scope.offsetTop && tx<(w+scope.offsetWidth)/2 && tx+room>(w-scope.offsetWidth)/2)
                ty=Math.max(100,scope.offsetTop-78);
            const dx=tx<x?tx+room:tx;
            c.strokeStyle='#a2f9ff';c.beginPath();c.moveTo(x,y);c.lineTo(dx,ty+9);c.stroke();
            mark(point,'','#b7ffff',3);
            if(selected){
                mark(project(p,survey.height(p)),'','#fff',7);
                mark(project(p,.12),'','#fff',7);
            }
            const value=survey.value(p), text=Math.abs(value-survey.mid)>survey.range?' ↑限幅':'';
            tag.hidden=false;
            tag.style.transform='translate('+Math.round(tx)+'px,'+Math.round(ty)+'px)';
            tag.style.width=room+'px';
            const compact=state.distance>90 && !selected;
            const detail=(p.vector?'|B₁| ':'S₁ ')+p.a.toFixed(2)+(p.vector?'   |B₂| ':'   S₂ ')+p.b.toFixed(2)+'\nD '+p.d.toFixed(2)+'   基线 '+survey.baseline().toFixed(2);
            const info=(selected?'#'+p.seq+'  ':'')+survey.label+'  '+value.toFixed(2)+' '+state.unit+text;
            const stamp=demo?'T + '+(p.ms/1000).toFixed(2)+' s':(p.lat.toFixed(6)+'  '+p.lon.toFixed(6));
            tag.textContent=info+(compact?'':'\n'+detail)+(selected?'\n'+stamp+'\n'+(p.sensorTime??'')+'  '+p.alt.toFixed(1)+' m · FIX '+p.fix:'');
            tag.title=stamp+'\n'+detail+'\n'+(p.alignment||p.source||'')+(p.axes?'\nXYZ  '+p.axes.join('  '):'');
        }
        return {draw,reset,track,trackResult:tracking.receive,configureTarget:review.configureTarget,inspectTarget:review.inspectTarget,
            renderPreview:review.renderPreview,close:review.close,syncVisibility:review.syncVisibility,
            signalPeaks:()=>signalPeaks,editingKey:review.editingKey,
            hoverPeak:point=>{hoverPeak=point;},
            inspectPeak(peak){
                if(!current || !signalPeaks.includes(peak) || !current.survey.history.includes(peak.point))return;
                const q=peak.point;
                selected=q;
                api.showArea(new T.Vector3(q.x,q.y,0),20);
                review.review(current,q,peak.number,peak);
            },
            resetDemo(){review.resetDemo(current?.demo);},
            clearChart(){geography=[];},zoom,bindChart,setEvidence,focusEvidence,
            candidates:()=>fixes,hasEvidence:()=>!!overlay || fixes.length>0,count:()=>fixes.length,
            pick(x,y){
                if(review.pick(x,y))return null;
                let best=16;
                selected=null;
                for(const {point,q} of picks){
                    const d=Math.hypot(point[0]-x,point[1]-y);
                    if(d<best){selected=q;best=d;}
                }
                if(selected && current?.settings.detectorEnabled && current.settings.peaks && current.settings.detector!=='obf' && Math.abs(current.survey.deviation(selected))>current.settings.threshold)
                    review.review(current,selected,peakIds.get(selected));
                return selected;
            },
            setChart(data,project) {
                if(data.type!=='FeatureCollection')throw Error('需要 GeoJSON FeatureCollection');
                const shapes=[];
                for(const {geometry:g} of data.features){
                    if(!g)continue;
                    const lines=g.type==='LineString'?[g.coordinates]:['Polygon','MultiLineString'].includes(g.type)?g.coordinates:
                        g.type==='MultiPolygon'?g.coordinates.flat():[];
                    for(const line of lines) {
                        if(!line.every(([lon,lat])=>Number.isFinite(lon)&&Number.isFinite(lat)&&Math.abs(lon)<=180&&Math.abs(lat)<=90))
                            throw Error('无效 WGS84 坐标');
                        shapes.push(line.map(([lon,lat])=>project(lon,lat,0)));
                    }
                }
                if(!shapes.length) throw Error('未找到海岸线或测区边界');
                geography=shapes;
            }
        };
    }
    global.MagTwinMap={create};
})(window);
