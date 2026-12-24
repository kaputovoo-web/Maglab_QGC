// Maglab DataRecorder CSV/TXT. The file carries probe attitude but no armed flag.
(function(global) {
    'use strict';
    // Timestamps are metadata, never the playback clock. Estimate cadence only
    // from advancing groups (a GPS clock may repeat for a whole second).
    function estimateHz(frames) {
        const rates=[];
        let anchor=0;
        for(let i=1;i<frames.length;i++){
            const span=frames[i].clock-frames[anchor].clock;
            if(span<0 || span>5000){anchor=i;continue;}
            if(span<500 && i<frames.length-1)continue;
            if(span>0)rates.push(1000*(i-anchor)/span);
            anchor=i;
        }
        rates.sort((a,b)=>a-b);
        const hz=rates[Math.floor(rates.length/2)];
        return hz>=1 && hz<=500?Math.round(hz*100)/100:20;
    }
    function parse(text,seconds=false,rate=0) {
        const lines=text.trim().split(/\r?\n/);
        const header=lines.shift().replace(/^\uFEFF/,'').split(/[,\t]/);
        // The two MagLab compensation controllers append a named column
        // to the original recording without replacing either probe.
        const vector=header[6]?.includes('磁通门1_X');
        const columns={};
        for(const [i,name] of header.entries()){
            if(/^AMC(?:\(nT\))?$/i.test(name.trim()))columns.amc=i;
            if(/^ITL-?ACNN(?:\(nT\))?$/i.test(name.trim()))columns.itl=i;
        }
        const rawCount=vector?23:25;
        if (header.length<rawCount || !(vector || header[6]?.includes('光泵1'))
            || !header[0].includes('时间') || !header[1].includes('经度') || !header[2].includes('纬度'))
            throw Error('需要 MagLab 原始记录或补偿 CSV');
        const frames=[];
        if(rate!==0 && !(Number.isFinite(rate) && rate>=1 && rate<=500))throw Error('采样率范围 1–500 Hz');
        let previous,day=0,skipped=0;
        for(const line of lines) {
            const f=line.split(/[,\t]/).map(s=>s.trim()===''?NaN:Number(s));
            const t=f[0], k=vector?18:11;
            if(f.length!==header.length || ![f[6],f[7]].every(Number.isFinite) || (!rate && (!Number.isFinite(t)||t<0))) {++skipped;continue;}
            const h=Math.floor(t/10000),m=Math.floor(t/100)%100,s=t%100;
            if(!rate && !seconds && (h>=24||m>=60||s>=60)) {++skipped;continue;}
            let time=Math.round(1000*(seconds?t:h*3600+m*60+s))+day;
            if (!seconds && previous-time>43200000) { day+=86400000;time+=86400000; }
            const a=vector?Math.hypot(f[6],f[7],f[8]):f[6];
            const b=vector?Math.hypot(f[9],f[10],f[11]):f[7];
            if(!Number.isFinite(a-b)) {++skipped;continue;}
            const corrected={};
            for(const [key,column] of Object.entries(columns))corrected[key]=f[column];
            if(!Object.values(corrected).every(Number.isFinite)){++skipped;continue;}
            frames.push({...corrected,source:'REPLAY',clock:Number.isFinite(time)?time:null,sensorTime:Number.isFinite(t)?t:null,seq:frames.length+skipped,
                lon:f[1],lat:f[2],alt:f[3],fix:f[4],roll:f[k],pitch:f[k+1],yaw:f[k+2],
                a,b,vector,axes:vector?f.slice(6,12):null});
            previous=time;
            if(frames.length>150000) throw Error('记录超过 15 万行，请分段回放');
        }
        if(!frames.length) throw Error('未找到有效样本，请核对时间格式');
        const hz=rate||estimateHz(frames);
        for(let i=0;i<frames.length;i++)frames[i].ms=i*1000/hz;
        return {frames,skipped,hz};
    }

    function create(T,parent,project,ground,record,release) {
        const {frames,skipped}=record;
        const root=new T.Group();
        root.name='Maglab_REPLAY';
        const uav=global.MagTwinModels.createVehicle(T);
        const survey=global.MagTwinSurvey.create(T,root,project,ground);
        root.add(uav.root);
        parent.add(root);
        let index=0, time=0, requested=0;
        // CSV has no Home. Keep the first-fix delta for the REL tape only.
        const startAlt=frames.find(p=>p.fix>=3 && [p.lat,p.lon,p.alt].every(Number.isFinite) &&
            Math.abs(p.lat)<=90 && Math.abs(p.lon)<=180 && (p.lat||p.lon))?.alt;
        const duration=frames.at(-1).ms;
        const player={ root, file:record.file,token:record.token,hz:record.hz, aircraft:uav.root, survey, skipped, duration, speed:1, playing:true,
            get ended(){return index===frames.length && time>=duration && !player.busy;},
            get relative(){return Number.isFinite(startAlt)?uav.root.position.z-startAlt:null;},
            get time(){return time;}, get busy(){return index<frames.length && frames[index].ms<=requested;},
            seek(t) {
                requested=Math.max(0,Math.min(duration,t));
                if(requested<time) { index=0; survey.reset(); uav.root.visible=false; time=0; }
            },
            step(dt) {
                if(player.playing && !player.busy) requested=Math.min(duration,requested+1000*dt*player.speed);
                const start=index;
                while(index<frames.length && frames[index].ms<=requested && index-start<512) ++index;
                if(index>start) survey.append(frames.slice(start,index));
                time=player.busy?frames[index-1].ms:requested;
                if(player.ended)player.playing=false;
                const p=frames[index-1];
                const valid=q=>q && q.fix>=3 && (q.lon||q.lat) && Math.abs(q.lon)<=180 && Math.abs(q.lat)<=90
                    && [q.roll,q.pitch,q.yaw,q.alt].every(Number.isFinite);
                uav.root.visible=!!valid(p) && time-p.ms<2000;
                if(uav.root.visible) {
                    const rad=Math.PI/180;
                    const pose=q=>new T.Quaternion().setFromEuler(new T.Euler(q.pitch*rad,q.roll*rad,-q.yaw*rad,'ZXY'));
                    uav.root.position.copy(project(p.lon,p.lat,p.alt));
                    uav.root.quaternion.copy(pose(p));
                    // GPS and attitude can update at different rates. Interpolate
                    // short holds independently, without changing measured samples.
                    const blend=(keys,apply)=>{
                        const i=index-1;
                        const same=q=>valid(q) && keys.every(k=>p[k]===q[k]);
                        let a=i,b=i+1;
                        while(a>0 && p.ms-frames[a-1].ms<=1000 && frames[a-1].seq+1===frames[a].seq && same(frames[a-1]))--a;
                        while(b<frames.length && frames[b].ms-p.ms<=1000 && frames[b].seq===frames[b-1].seq+1 && same(frames[b]))++b;
                        const next=frames[b];
                        if(!valid(next) || next.seq!==frames[b-1].seq+1 || next.ms-frames[a].ms>1000 ||
                            (a>0 && same(frames[a-1])))return;
                        apply(next,(time-frames[a].ms)/(next.ms-frames[a].ms));
                    };
                    blend(['lon','lat'],(next,alpha)=>{
                        const end=project(next.lon,next.lat,p.alt);
                        if(end.distanceTo(uav.root.position)<50)uav.root.position.lerp(end,alpha);
                    });
                    blend(['alt'],(next,alpha)=>{
                        if(Math.abs(next.alt-p.alt)<50)uav.root.position.z+=alpha*(next.alt-p.alt);
                    });
                    blend(['roll','pitch','yaw'],(next,alpha)=>uav.root.quaternion.slerp(pose(next),alpha));
                }
                return time;
            },
            dispose(){survey.dispose(); uav.dispose(); release(root);}
        };
        player.step(0);
        return player;
    }
    global.MagTwinReplay={parse,create};
})(window);
