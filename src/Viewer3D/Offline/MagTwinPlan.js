// Local ENU simulation only. No Vehicle, mission-controller or recording access.
(function(global){
    'use strict';
    const rad=Math.PI/180,storageKey='maglab.twin.simulation.v1';
    const limit=16;
    const seed=()=>({kind:'',depth:8,yaw:0,momentNED:[0,0,1200],chi:0,volume:1,speed:0});
    const label=id=>'D'+String(id).padStart(2,'0');
    const defaults=()=>({recordData:true,lat:35.800117,lon:120.399734,mode:'rows',length:48,spacing:6,rows:6,
        bearing:90,altitude:18,speed:3.4,points:[],targets:[{id:1,xy:[12,-21],selection:seed()}],
        airframe:'UAV_Upright',wingMounts:{...global.MagTwinModels.wingMounts},radius:25,pitch:25,turns:5,rotation:0,clockwise:true});
    const ranges={length:[5,1000],spacing:[2,150],rows:[1,24],bearing:[0,360],altitude:[1,300],speed:[.5,40],
        radius:[0,2500],pitch:[1,500],turns:[.5,50],rotation:[0,360]};
    const modes=['rows','spiral','custom'];
    const planes={copter:'UAV_Upright',wing:'Q3000'};
    function frame(p){
        const c=Math.cos(p.lat*rad),w=1-.0066943799901413165*Math.sin(p.lat*rad)**2;
        const east=6378137*rad*c/Math.sqrt(w), north=6335439.327*rad/w**1.5;
        return {
            coordinates:q=>({lon:p.lon+q.x/east,lat:p.lat+q.y/north}),
            local:(lon,lat)=>[(lon-p.lon)*east,(lat-p.lat)*north]
        };
    }
    const mountRanges={nose:[.01,10],noseDown:[-2,2],tail:[.01,10],tailDown:[-2,2]};
    function valid(p){
        const point=q=>Array.isArray(q) && q.length===2 && q.every(x=>Number.isFinite(x)&&Math.abs(x)<=5000);
        return p && Number.isFinite(p.lat) && Math.abs(p.lat)<=85 && Number.isFinite(p.lon) && Math.abs(p.lon)<180 &&
            modes.includes(p.mode) && Number.isInteger(p.rows) && typeof p.clockwise==='boolean' &&
            p.wingMounts && Object.entries(mountRanges).every(([k,[lo,hi]])=>{
                const v=p.wingMounts[k];return Number.isFinite(v) && v>=lo && v<=hi;
            }) &&
            Object.values(planes).includes(p.airframe) && Array.isArray(p.targets) && p.targets.length<=limit &&
            p.targets.every(t=>t && Number.isSafeInteger(t.id) && t.id>0 && point(t.xy) &&
                global.MagTwinTargets.validSource(t.selection) && (t.selection.motion!=='drawn' ||
                    t.selection.track.every(([x,y])=>point([x+t.xy[0],y+t.xy[1]])))) &&
            new Set(p.targets.map(t=>t.id)).size===p.targets.length &&
            Object.entries(ranges).every(([k,[lo,hi]])=>Number.isFinite(p[k]) && p[k]>=lo && p[k]<=hi) &&
            Array.isArray(p.points) && p.points.length<=64 && p.points.every(point);
    }
    function arcPosition(arc,distance){
        const az=arc.angle+arc.direction*(distance-arc.start)/arc.radius;
        return {x:arc.x+arc.radius*Math.sin(az),y:arc.y+arc.radius*Math.cos(az)};
    }
    function route(p){
        if(!valid(p))throw Error('请检查航线参数与坐标');
        const line=[];
        let distance=0;
        function add(x,y,waypoint=true){
            const prev=line.at(-1);
            if(prev){
                const step=Math.hypot(x-prev.x,y-prev.y);
                if(step<.01)return;
                distance+=step;
            }
            line.push({x,y,z:p.altitude,distance,waypoint});
        }
        if(p.mode!=='spiral')add(0,0);
        if(p.mode==='spiral'){
            // Same offset centres and growing semicircles as SpiralPlanStrategy.
            // The selected WGS84 position is the survey centre, not a lead-in leg.
            const r0=Math.max(1,p.radius||p.pitch), angle=p.rotation*rad;
            const direction=p.clockwise?1:-1;
            const halfTurns=p.turns*2;
            if(r0+(Math.ceil(halfTurns)-1)*p.pitch/2+p.pitch/4>5000)
                throw Error('螺旋半径超出 5 km');
            for(let k=0;k<halfTurns;k++){
                const r=r0+k*p.pitch/2, offset=(k%2?1:-1)*p.pitch/4;
                const sweep=Math.PI*Math.min(1,halfTurns-k);
                const steps=Math.ceil(sweep/(Math.PI/64));
                const arc={x:offset*Math.sin(angle),y:offset*Math.cos(angle),angle:angle+direction*k*Math.PI,
                    radius:r,direction,start:distance};
                for(let j=k?1:0;j<=steps;j++){
                    distance=arc.start+r*sweep*j/steps;
                    const point=arcPosition(arc,distance);
                    line.push({...point,z:p.altitude,distance,arc,waypoint:j===0||j===steps});
                }
            }
        }else if(p.mode==='custom'){
            for(const [x,y] of p.points)add(x,y);
        }else{
            const a=p.bearing*rad, s=Math.sin(a), c=Math.cos(a);
            const at=(u,v,wp)=>add(u*s+v*c,u*c-v*s,wp);
            for(let row=0;row<p.rows;row++){
                const u=row%2?0:p.length,v=row*p.spacing;
                at(u,v,true);
                if(row===p.rows-1)break;
                for(let j=1;j<=24;j++){
                    const angle=Math.PI*j/24;
                    at(u+(row%2?-1:1)*p.spacing*.5*Math.sin(angle),v+p.spacing*.5*(1-Math.cos(angle)),j===24);
                }
            }
        }
        const project=frame(p).coordinates;
        if([...line,...p.targets.map(({xy:[x,y]})=>({x,y}))].some(q=>Math.abs(project(q).lon)>180))
            throw Error('测区跨越日期变更线，请调整起点');
        return line;
    }
    function load(){
        try{
            const legacy=JSON.parse(global.localStorage.getItem(storageKey));
            const saved={...defaults(),...legacy};
            if(legacy?.target && !legacy.targets){
                // The former background boat was not a user-defined magnetic source.
                saved.targets=[{id:1,xy:legacy.target,selection:{...seed(),...legacy.anomaly}}];
                delete saved.target;delete saved.ship;delete saved.anomaly;
            }
            for(const t of saved.targets)global.MagTwinTargets.detachMissing(t.selection);
            if(route(saved).length>1)return saved;
        }catch(_){ /* Older preference, or local storage unavailable. */ }
        return defaults();
    }
    // Preview just the selected source. Use the flight sampler's clock and
    // geometry so the cursor lands on the right turn even on a spiral.
    function wavePreview(T,el,redraw){
        const panel=el('simWave'),curve=el('simWaveCurve'),readout=el('simWaveValue');
        const channels=['simWaveA','simWaveB','simWaveD'].map(el);
        let channel=0,hover=null,request=null,job=null,data=null,reference=null;
        let id=null,refineAt=0,quickAt=0,fadeAt=0;
        function clear(){
            request=job=data=reference=id=hover=null;
            quickAt=0;
            panel.hidden=true;
            readout.textContent='';
        }
        function schedule(plan,line,entry,moved){
            if(!entry || line.length<2)return clear();
            if(id!==entry.id)clear();
            id=entry.id;
            if(moved){
                reference??=data;
                fadeAt=performance.now()+1400;
            }else reference=null;
            hover=null;
            job=null;
            request={plan,line,entry};
            refineAt=performance.now()+90;
            panel.hidden=false;
            if(!data)paint();
        }
        function peakIndex(v){
            let best=0;
            for(let i=1;i<v.length;i++)if(Math.abs(v[i])>Math.abs(v[best]))best=i;
            return best;
        }
        function paint(fade=1){
            const c=curve.getContext('2d'),w=curve.width,h=curve.height,mid=h/2;
            c.clearRect(0,0,w,h);
            if(!data){readout.textContent='…';return;}
            const v=data.values[channel],peak=peakIndex(v),prior=reference?.values[channel];
            const i=hover===null?peak:Math.round(hover*(v.length-1));
            const value=v[i],a=Math.abs(value);
            const digits=a>0 && a<.1?3:2;
            const text=a>=1e5 || (a>0 && a<.001)?value.toExponential(2):value.toFixed(digits);
            readout.textContent=(data.approximate?'≈ ':'')+(value>0?'+':'')+text+' nT';
            readout.title=hover===null?'绝对值最大的有符号峰值':'航线采样值';
            // Keep both placements on one symmetric scale during comparison.
            const current=Math.max(Math.abs(v[peak]),1e-8);
            const shared=prior?Math.max(current,Math.abs(prior[peakIndex(prior)])):current;
            // Fade out the reference before zooming in on a weaker signal.
            const range=current+(shared-current)*Math.min(1,fade*2);
            const x=(k,n)=>12+(w-24)*k/Math.max(1,n-1);
            const y=b=>mid-b*(mid-14)/range;
            c.save();
            c.beginPath();
            for(let k=1;k<4;k++){c.moveTo(w*k/4,4);c.lineTo(w*k/4,h-4);}
            c.strokeStyle='#dae9ed';c.lineWidth=2;c.stroke();
            c.beginPath();c.moveTo(0,mid);c.lineTo(w,mid);
            c.strokeStyle='#b3cdd3';c.stroke();
            function trace(series){
                c.beginPath();
                for(let k=0;k<series.length;k++)c.lineTo(x(k,series.length),y(series[k]));
            }
            c.lineJoin=c.lineCap='round';
            if(prior && fade>.5){
                c.globalAlpha=2*fade-1;
                c.setLineDash([9,10]);c.strokeStyle='#86a1af';c.lineWidth=3;
                trace(prior);c.stroke();c.setLineDash([]);c.globalAlpha=1;
            }
            const fill=c.createLinearGradient(0,0,0,h);
            fill.addColorStop(0,'#0bb7a74a');fill.addColorStop(.5,'#0bb7a707');fill.addColorStop(1,'#0bb7a74a');
            trace(v);c.strokeStyle='#00877e';c.lineWidth=5;c.stroke();
            c.lineTo(w-12,mid);c.lineTo(12,mid);c.closePath();c.fillStyle=fill;c.fill();
            const px=x(i,v.length),py=y(value);
            if(hover!==null){
                c.strokeStyle='#438a93';c.lineWidth=2;c.beginPath();c.moveTo(px,0);c.lineTo(px,h);c.stroke();
                c.textAlign=px>w/2?'right':'left';c.font='600 32px system-ui';
                const at=px+(px>w/2?-14:14),time=data.timeAt(i).toFixed(1)+' s';
                c.strokeStyle='#f5fbfd';c.lineWidth=8;c.strokeText(time,at,34);
                c.fillStyle='#235360';c.fillText(time,at,34);
            }
            c.beginPath();c.arc(px,py,10,0,2*Math.PI);
            c.fillStyle='#e7962c';c.fill();c.strokeStyle='#fff';c.lineWidth=4;c.stroke();
            c.restore();
        }
        function tick(now,dragging){
            if(!request && !job && !reference)return;
            let dirty=false;
            if(reference && dragging)fadeAt=now+1400;
            const fade=Math.max(0,1-(now-fadeAt)/320);
            if(reference && fade<1){dirty=true;if(!fade)reference=null;}
            try{
                if(request && (now>=quickAt || now>=refineAt)){
                    const {plan,line,entry}=request;
                    const quick=now<refineAt;
                    job=global.MagTwinMarine.response(T,plan,entry,quick?240:12000,line);
                    if(!quick)request=null;
                    quickAt=now+50;
                }
                if(job){
                    const until=performance.now()+2;
                    for(let i=0;i<4;i++){
                        const step=job.next();
                        if(step.done){
                            data=step.value;job=null;dirty=true;
                            if(hover!==null)redraw();
                            if(!data?.approximate)request=null;
                            break;
                        }
                        if(performance.now()>=until)break;
                    }
                }
                if(dirty)paint(Math.min(1,fade));
            }catch(e){
                clear();
                console.warn('Simulation waveform:',e.message);
            }
        }
        channels.forEach((button,i)=>button.onclick=()=>{
            channel=i;
            channels.forEach((b,j)=>b.setAttribute('aria-pressed',String(i===j)));
            paint();
        });
        curve.onpointermove=curve.onpointerdown=e=>{
            if(!data)return;
            const r=curve.getBoundingClientRect();
            hover=Math.max(0,Math.min(1,((e.clientX-r.left)*curve.width/r.width-12)/(curve.width-24)));
            paint();redraw();
        };
        curve.onpointercancel=curve.onpointerleave=()=>{
            if(hover===null)return;
            hover=null;paint();redraw();
        };
        function location(){
            if(hover===null || !data)return null;
            return data.pose(data.timeAt(Math.round(hover*(data.values[channel].length-1))));
        }
        return {schedule,clear,tick,location};
    }
    function editor(T,el,apply,configureTarget){
        const panel=el('simulation'), canvas=el('simChart'), form=el('simForm');
        let draft, tool, scale, cx, cy, vertices=[], drag=null,active=-1;
        const igrf=global.MagTwinField.model();
        const fields=Object.keys(ranges);
        let speedEdited=false,selected=0;
        const current=()=>draft.targets[selected];
        const wave=wavePreview(T,el,()=>draw(false,false));
        // Keep strokes separate until Done. Cancelling never mutates the simulation.
        let ink=null;
        const inkSpeed=el('inkSpeed'),shuttle=el('inkShuttle');
        const pathFor=t=>ink && t===current()?ink.points:
            t.selection.motion==='drawn'?t.selection.track:null;
        function editTrack(enabled){
            drag=null;
            el('simInk').hidden=inkSpeed.disabled=!enabled;
            el('simPins').hidden=enabled;
            for(const id of ['simModes','simParams','simTargets','simReset'])el(id).inert=enabled;
            if(!enabled){ink=null;return;}
            const t=current();
            ink={points:[...(pathFor(t)||[])],undo:[]};
            el('inkName').textContent=label(t.id);
            inkSpeed.value=t.selection.speed||1;
            shuttle.checked=!!t.selection.shuttle;
            select('target');draw(true);
        }
        el('simDraw').onclick=()=>editTrack(true);
        el('inkCancel').onclick=()=>{editTrack(false);draw(true);};
        el('inkDone').onclick=()=>{
            if(!ink.points.length || !inkSpeed.reportValidity())return;
            const t=current();
            t.selection={...t.selection,motion:'drawn',track:ink.points,speed:Number(inkSpeed.value),shuttle:shuttle.checked};
            editTrack(false);select('target');draw(true);
        };
        el('inkClear').onclick=()=>{
            ink.undo.push(ink.points);ink.points=[];draw();
        };
        el('inkUndo').onclick=()=>{
            if(ink.undo.length)ink.points=ink.undo.pop();
            draw();
        };
        inkSpeed.oninput=shuttle.onchange=()=>draw();
        function sketch(e,first=false,final=false){
            const {u,v,xy}=pointer(e);
            if(u<0 || u>canvas.width || v<0 || v>canvas.height || xy.some(n=>Math.abs(n)>5000))return;
            const [x,y]=current().xy;
            const next=[xy[0]-x,xy[1]-y],prev=ink.points.at(-1)||[0,0];
            if(first)ink.start=ink.points.length;
            const dist=Math.hypot(next[0]-prev[0],next[1]-prev[1]);
            if(dist<.01 || dist*scale<(final?1:first?4:9))return;
            if(ink.points.length>=256){el('simMessage').textContent='轨迹已达 256 点';return;}
            if(ink.start===ink.points.length){
                if(ink.undo.length>=64)ink.undo.shift();
                ink.undo.push(ink.points.slice());
            }
            ink.points.push(next);
            draw();
        }
        const field=key=>el(key==='rows'?'sim_rowsCount':'sim_'+key);
        function baseline(){
            const m=draft.wingMounts;
            el('simBaseline').textContent=Math.hypot(m.nose+m.tail,m.noseDown-m.tailDown).toFixed(3)+' m';
        }
        for(const [key,[lo,hi]] of Object.entries(mountRanges)){
            const input=field(key);
            input.min=lo;input.max=hi;
            input.onchange=()=>{
                if(!input.checkValidity())return;
                draft.wingMounts[key]=Number(input.value);
                baseline();draw();
            };
        }
        function aircraft(){
            const wing=draft.airframe===planes.wing;
            el('simMounts').hidden=!wing;
            for(const key of Object.keys(mountRanges)){
                field(key).disabled=!wing;
                field(key).value=draft.wingMounts[key];
            }
            baseline();
            for(const [id,type] of Object.entries(planes))
                el('sim_'+id).setAttribute('aria-pressed',String(draft.airframe===type));
        }
        function direction(){
            el('sim_cw').setAttribute('aria-pressed',String(draft.clockwise));
            el('sim_ccw').setAttribute('aria-pressed',String(!draft.clockwise));
        }
        global.addEventListener?.('maglab-models',()=>{
            if(!draft)return;
            for(const t of draft.targets)global.MagTwinTargets.detachMissing(t.selection);
            targetTitle();
            if(!panel.hidden)draw();
        });
        function targetTitle(){
            const item=current();
            const kind=item?.selection.kind;
            const category=item?.selection.motionCategory;
            el('simDraw').hidden=!item || !(global.MagTwinTargets.isSubmersible(kind,category) || global.MagTwinTargets.isSurface(kind,category));
            el('simDraw').textContent=item?.selection.motion==='drawn'?'编辑轨迹':'手绘轨迹';
            el('simWaveId').textContent=item?label(item.id):'';
            el('simKind').textContent=item?global.MagTwinTargets.catalog[item.selection.kind].title:'—';
            el('simModel').disabled=el('simRemove').disabled=el('sim_target').disabled=!item;
            el('simAdd').disabled=draft.targets.length>=limit;
            const list=el('simList');
            list.textContent='';
            draft.targets.forEach((t,i)=>{
                const b=document.createElement('button');
                b.type='button';b.id='simPick'+t.id;b.textContent=label(t.id);
                b.title=global.MagTwinTargets.catalog[t.selection.kind].title;
                b.setAttribute('aria-pressed',String(i===selected));
                b.onclick=()=>{select('target',i);draw(true);};
                list.appendChild(b);
                if(i===selected && b.offsetWidth)
                    list.scrollLeft=b.offsetLeft-list.clientWidth/2+b.offsetWidth/2;
            });
        }
        const pos=()=>tool==='start'?[0,0]:tool==='point'?draft.points[active]:current()?.xy;
        function coordinates(){
            const xy=pos();
            const ll=xy?frame(draft).coordinates({x:xy[0],y:xy[1]}):null;
            for(const key of ['lon','lat'])el('sim_'+key).value=ll?ll[key].toFixed(7):'';
        }
        function draw(fit=false,refreshWave=true,moved=false){
            let line;
            try{line=route(draft);}
            catch(e){wave.clear();el('simMessage').textContent=e.message;el('simRun').disabled=true;return;}
            if(refreshWave){
                let entry=current();
                if(ink){
                    const selection={...entry.selection,motion:'drawn',track:ink.points.slice(),
                        speed:Number(inkSpeed.value),shuttle:shuttle.checked};
                    entry=global.MagTwinTargets.validSource(selection)?{...entry,selection}:null;
                }
                wave.schedule(draft,line,entry,moved);
            }
            el('simMessage').textContent='';
            const ambient=igrf.field(draft.lat,draft.lon,draft.altitude);
            el('simBackground').textContent='IGRF-14 · '+Math.round(Math.hypot(...ambient))+' nT';
            const end=line.at(-1);
            el('simRun').disabled=!!ink || line.length<2;
            el('simInfo').textContent=Math.round(end.distance)+' m  ·  '+Math.round(end.distance/draft.speed)+' s';
            el('simUndo').disabled=draft.mode!=='custom'||!draft.points.length;
            const w=canvas.width,h=canvas.height,c=canvas.getContext('2d');
            const bounds=[...line.map(p=>[p.x,p.y]),...draft.targets.map(t=>t.xy)];
            for(const t of draft.targets){
                const path=pathFor(t);
                if(path)for(const [x,y] of path)bounds.push([t.xy[0]+x,t.xy[1]+y]);
            }
            if(ink){
                el('inkUndo').disabled=!ink.undo.length;
                el('inkClear').disabled=el('inkDone').disabled=!ink.points.length;
                let length=0,a=0,b=0;
                for(const [x,y] of ink.points){
                    length+=Math.hypot(x-a,y-b);a=x;b=y;
                }
                el('simInfo').textContent=length.toFixed(1)+' m'+
                    (+inkSpeed.value>0?'  ·  '+(length/inkSpeed.value).toFixed(1)+' s':'');
            }
            if(fit || !scale){
                const xs=bounds.map(p=>p[0]),ys=bounds.map(p=>p[1]);
                const l=Math.min(...xs),r=Math.max(...xs),b=Math.min(...ys),t=Math.max(...ys);
                cx=(l+r)/2;cy=(b+t)/2;
                scale=Math.min((w-150)/Math.max(60,r-l),(h-126)/Math.max(46,t-b));
            }
            const x=v=>w/2+(v-cx)*scale,y=v=>h/2-(v-cy)*scale;
            c.fillStyle='#0b3548';c.fillRect(0,0,w,h);
            const base=10**Math.floor(Math.log10(56/scale));
            const grid=base*[1,2,5,10].find(n=>n*base*scale>=56);
            c.strokeStyle='#225668';c.lineWidth=1;c.beginPath();
            for(let i=x(0)%(grid*scale);i<w;i+=grid*scale){c.moveTo(i,0);c.lineTo(i,h);}
            for(let j=y(0)%(grid*scale);j<h;j+=grid*scale){c.moveTo(0,j);c.lineTo(w,j);}
            c.stroke();c.font='600 20px system-ui';c.fillStyle='#c0e1eb';
            c.fillText('N ↑',w-63,36);c.fillText(grid+' m',20,h-18);c.fillRect(20,h-53,grid*scale,3);
            c.beginPath();c.strokeStyle='#50e4d0';c.lineWidth=4;c.lineJoin='round';
            for(const p of line)c.lineTo(x(p.x),y(p.y));
            c.stroke();
            const sample=wave.location();
            if(sample){
                const u=x(sample.x),v=y(sample.y);
                c.beginPath();c.arc(u,v,15,0,2*Math.PI);c.fillStyle='#54ead74d';c.fill();
                c.beginPath();c.arc(u,v,8,0,2*Math.PI);c.fillStyle='#f6ae45';c.fill();
                c.strokeStyle='#fff';c.lineWidth=3;c.stroke();
            }
            vertices=[];
            function pin(kind,coords,label,color,index=-1){
                const u=x(coords[0]),v=y(coords[1]);
                vertices.push({kind,index,u,v});
                c.fillStyle=color;
                const chosen=tool===kind && (kind==='start'||active===index);
                if(kind==='target'){
                    global.MagTwinTargets.sourceMarker(c,u,v,color,11,chosen);
                }else{
                    c.beginPath();c.arc(u,v,kind==='point'?7:10,0,Math.PI*2);c.fill();
                    c.lineWidth=3;c.strokeStyle='#092837';c.stroke();
                    if(chosen){
                        c.strokeStyle=color;c.beginPath();c.arc(u,v,16,0,Math.PI*2);c.stroke();
                    }
                }
                c.lineWidth=5;c.strokeStyle='#0b3548';
                const left=kind==='start'||u>w-75;
                const tx=u+(left?-15:15),ty=v+(kind==='target'?26:-13);
                c.textAlign=left?'right':'left';
                c.strokeText(label,tx,ty);c.fillText(label,tx,ty);
                c.textAlign='left';
            }
            if(draft.mode==='custom')draft.points.forEach((p,i)=>pin('point',p,String(i+2),'#befef5',i));
            if(draft.mode==='spiral'){
                const [p,q]=line;
                c.save();
                c.translate(x(p.x),y(p.y));c.rotate(Math.atan2(p.y-q.y,q.x-p.x));
                c.fillStyle='#edfffb';c.lineWidth=2;c.strokeStyle='#0b3548';
                c.beginPath();c.moveTo(18,0);c.lineTo(-7,10);c.lineTo(-2,0);c.lineTo(-7,-10);
                c.closePath();c.fill();c.stroke();c.restore();
            }
            pin('start',[0,0],draft.mode==='custom'?'1':draft.mode==='spiral'?'中心':'起点','#5cfae4');
            for(const item of draft.targets){
                const path=pathFor(item);
                if(path){
                    const [a,b]=item.xy;
                    const editing=ink && item===current();
                    c.strokeStyle=editing?'#ffca63':'#ffcd77';c.lineWidth=editing?4:2;
                    c.beginPath();c.moveTo(x(a),y(b));
                    for(const [dx,dy] of path)c.lineTo(x(a+dx),y(b+dy));
                    c.stroke();
                    if(path.length){
                        const [dx,dy]=path.at(-1);
                        c.beginPath();c.arc(x(a+dx),y(b+dy),6,0,Math.PI*2);
                        c.fillStyle=c.strokeStyle;c.fill();
                    }
                    continue;
                }
                if(!item.selection.speed)continue;
                c.strokeStyle='#ffcd77';c.lineWidth=2;c.beginPath();
                const duration=Math.min(120,end.distance/draft.speed);
                for(let t=0;t<=96;t++){
                    const p=global.MagTwinField.sourcePosition(item,t*duration/96);
                    c.lineTo(x(p.x),y(p.y));
                }
                c.stroke();
            }
            draft.targets.forEach((item,i)=>pin('target',item.xy,label(item.id),
                global.MagTwinTargets.sourceColor(item.selection),i));
        }
        function select(kind,index=-1){
            if(kind==='target'){
                if(!draft.targets.length)return;
                if(index>=0)selected=index;
                index=selected;targetTitle();
            }
            tool=kind;active=index;
            for(const name of ['start','point','target'])
                el('sim_'+name).setAttribute('aria-pressed',String(name===tool));
            coordinates();
        }
        function sync(fit=true){
            for(const key of fields)field(key).value=draft[key];
            el('simRecord').checked=draft.recordData!==false;
            const custom=draft.mode==='custom',spiral=draft.mode==='spiral',rows=draft.mode==='rows';
            el('simRows').hidden=!rows;
            el('simSpiral').hidden=!spiral;
            el('sim_start').textContent=spiral?'中心':'起点';
            for(const key of ['length','bearing','rows','spacing'])field(key).disabled=!rows;
            for(const key of ['radius','pitch','turns','rotation'])field(key).disabled=!spiral;
            el('sim_point').hidden=el('simUndo').hidden=!custom;
            for(const name of modes)el('sim_'+name).setAttribute('aria-pressed',String(draft.mode===name));
            selected=Math.min(selected,Math.max(0,draft.targets.length-1));
            aircraft();direction();targetTitle();
            select(custom?'point':'start',draft.points.length-1);
            draw(fit);
        }
        function place(xy){
            if(xy.some(v=>!Number.isFinite(v)||Math.abs(v)>5000)){
                el('simMessage').textContent='位置超出测区';return false;
            }
            if(tool==='start'){
                const ll=frame(draft).coordinates({x:xy[0],y:xy[1]});
                const shift=([x,y])=>[x-xy[0],y-xy[1]];
                const updated={...draft,...ll,targets:draft.targets.map(t=>({...t,xy:shift(t.xy)})),points:draft.points.map(shift)};
                if(!valid(updated))return false;
                draft=updated;cx-=xy[0];cy-=xy[1];
            }else if(tool==='point'){
                if(active<0){
                    if(draft.points.length>=64){el('simMessage').textContent='最多 64 个附加航点';return false;}
                    active=draft.points.length;
                }
                draft.points[active]=xy;
            }else{
                const t=current();
                if(pathFor(t)?.some(([x,y])=>Math.abs(xy[0]+x)>5000 || Math.abs(xy[1]+y)>5000)){
                    el('simMessage').textContent='轨迹超出测区';return false;
                }
                t.xy=xy;
            }
            coordinates();draw(false,true,tool==='target');return true;
        }
        function pointer(e){
            const r=canvas.getBoundingClientRect();
            const u=(e.clientX-r.left)*canvas.width/r.width,v=(e.clientY-r.top)*canvas.height/r.height;
            return {u,v,xy:[cx+(u-canvas.width/2)/scale,cy-(v-canvas.height/2)/scale]};
        }
        canvas.onpointerdown=e=>{
            if(e.button!==0)return;
            if(ink){
                if(drag!==null)return;
                drag=e.pointerId;canvas.setPointerCapture(drag);sketch(e,true);return;
            }
            const {u,v,xy}=pointer(e);
            let pin=null,dist=18;
            for(const p of vertices){
                const d=Math.hypot(u-p.u,v-p.v);
                if(d<dist || (d===dist && p.kind===tool)){pin=p;dist=d;}
            }
            if(pin)select(pin.kind,pin.index);
            else{
                if(tool==='point')active=-1;
                if(!place(xy))return;
            }
            drag=e.pointerId;canvas.setPointerCapture(drag);
            if(pin)draw();
        };
        canvas.onpointermove=e=>{
            if(drag!==e.pointerId)return;
            if(ink)sketch(e);
            else place(pointer(e).xy);
        };
        canvas.onpointerup=e=>{
            if(drag!==e.pointerId)return;
            if(ink)sketch(e,false,true);
            drag=null;
        };
        canvas.onpointercancel=canvas.onlostpointercapture=()=>drag=null;
        for(const name of modes)el('sim_'+name).onclick=()=>{draft.mode=name;sync();};
        for(const [id,type] of Object.entries(planes))el('sim_'+id).onclick=()=>{
            if(draft.airframe===type)return;
            // Only swap the initial suggested speed; preserve operator overrides.
            const speed=field('speed');
            if(!speedEdited && draft.speed===(id==='wing'?3.4:18))speed.value=draft.speed=id==='wing'?18:3.4;
            draft.airframe=type;aircraft();draw();
        };
        for(const id of ['cw','ccw'])el('sim_'+id).onclick=()=>{
            draft.clockwise=id==='cw';direction();draw();
        };
        el('simRecord').onchange=()=>{draft.recordData=el('simRecord').checked;};
        el('simAdd').onclick=()=>{
            if(draft.targets.length>=limit)return;
            let id=1;
            while(draft.targets.some(t=>t.id===id))++id;
            let point;
            try{point=route(draft);}catch(e){el('simMessage').textContent=e.message;return;}
            const size=point.at(-1).distance;
            const occupied=([x,y])=>draft.targets.some(t=>Math.hypot(t.xy[0]-x,t.xy[1]-y)<3);
            let xy;
            for(let i=0;i<=limit;i++){
                const d=size*((.5+i*.381966)%1);
                const j=Math.max(1,point.findIndex(p=>p.distance>=d));
                const a=point[j-1],b=point[j];
                const u=b?(d-a.distance)/(b.distance-a.distance):0;
                xy=b?[a.x+u*(b.x-a.x),a.y+u*(b.y-a.y)]:[12+i*4,0];
                if(xy.every(v=>Math.abs(v)<=5000) && !occupied(xy))break;
            }
            if(occupied(xy)||xy.some(v=>Math.abs(v)>5000))xy=[12+id*5,0];
            draft.targets.push({id,xy,selection:seed()});
            select('target',draft.targets.length-1);draw(true);
        };
        el('simRemove').onclick=()=>{
            if(!current())return;
            draft.targets.splice(selected,1);
            selected=Math.min(selected,Math.max(0,draft.targets.length-1));
            targetTitle();
            select(current()?'target':'start');draw(true);
        };
        el('simModel').onclick=()=>{
            const entry=current();
            if(!entry)return;
            const [x,y]=entry.xy;
            configureTarget(frame(draft).coordinates({x,y}),entry.selection,selection=>{
                entry.selection=selection;
                select('target');draw();
            },label(entry.id),draft,entry);
        };
        for(const name of ['start','target','point'])el('sim_'+name).onclick=()=>{
            select(name,name==='point'?draft.points.length-1:-1);draw();
        };
        for(const key of fields){
            const input=field(key);
            [input.min,input.max]=ranges[key];
            input.onchange=()=>{
                if(!input.checkValidity())return;
                if(key==='speed')speedEdited=true;
                draft[key]=+input.value;draw(true);
            };
        }
        for(const key of ['lon','lat'])el('sim_'+key).onchange=()=>{
            const input=el('sim_'+key);
            if(!input.checkValidity() || input.value==='')return;
            if(tool==='start'){
                // Entering a new geographic origin relocates the whole local survey.
                draft[key]=Number(input.value);
                draw(true);
            }else{
                const lon=el('sim_lon').value,lat=el('sim_lat').value;
                if(lon!=='' && lat!=='' && place(frame(draft).local(+lon,+lat)))draw(true,false);
            }
        };
        el('simUndo').onclick=()=>{draft.points.pop();sync(false);};
        el('simFit').onclick=()=>draw(true,false);
        el('simPlus').onclick=()=>{scale=Math.min(80,scale*1.35);draw(false,false);};
        el('simMinus').onclick=()=>{scale=Math.max(.06,scale/1.35);draw(false,false);};
        el('simReset').onclick=()=>{draft=defaults();speedEdited=false;sync();};
        const close=()=>{wave.clear();panel.hidden=true;editTrack(false);};
        el('simCancel').onclick=close;
        form.onsubmit=e=>{
            e.preventDefault();
            if(ink || !draft || !valid(draft) || el('simRun').disabled)return;
            draft.recordData=el('simRecord').checked;
            draft.focusId=current()?.id;
            if(apply(draft)){
                try{global.localStorage.setItem(storageKey,JSON.stringify(draft));}catch(_){}
                close();
            }
        };
        return {open(plan){
            editTrack(false);
            draft=JSON.parse(JSON.stringify(plan));
            for(const t of draft.targets)global.MagTwinTargets.detachMissing(t.selection);
            speedEdited=false;
            selected=Math.max(0,draft.targets.findIndex(t=>t.id===draft.focusId));
            el('simMounts').open=false;
            panel.hidden=false;sync();
            el('simGrid').scrollTop=0;
        },close,tick:now=>wave.tick(now,drag!==null)};
    }
    global.MagTwinPlan=Object.freeze({defaults,load,route,arcPosition,frame,editor,label});
})(window);
