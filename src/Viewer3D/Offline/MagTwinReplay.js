// Maglab DataRecorder CSV/TXT. The file carries probe attitude but no armed flag.
(function(global) {
    'use strict';
    function parse(text,seconds=false) {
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
        let start,previous,day=0,skipped=0;
        for(const line of lines) {
            const f=line.split(/[,\t]/).map(s=>s.trim()===''?NaN:Number(s));
            const t=f[0], k=vector?18:11;
            if(f.length!==header.length || ![t,f[6],f[7]].every(Number.isFinite)||t<0) {++skipped;continue;}
            const h=Math.floor(t/10000),m=Math.floor(t/100)%100,s=t%100;
            if(!seconds && (h>=24||m>=60||s>=60)) {++skipped;continue;}
            let time=Math.round(1000*(seconds?t:h*3600+m*60+s))+day;
            if (!seconds && previous-time>43200000) { day+=86400000;time+=86400000; }
            if(previous>time) { ++skipped;continue; }
            const a=vector?Math.hypot(f[6],f[7],f[8]):f[6];
            const b=vector?Math.hypot(f[9],f[10],f[11]):f[7];
            if(!Number.isFinite(a-b)) {++skipped;continue;}
            const corrected={};
            for(const [key,column] of Object.entries(columns))corrected[key]=f[column];
            if(!Object.values(corrected).every(Number.isFinite)){++skipped;continue;}
            if(start===undefined) start=time;
            frames.push({...corrected,source:'REPLAY',ms:time-start,sensorTime:t,seq:frames.length+skipped,
                lon:f[1],lat:f[2],alt:f[3],fix:f[4],roll:f[k],pitch:f[k+1],yaw:f[k+2],
                a,b,vector,axes:vector?f.slice(6,12):null});
            previous=time;
            if(frames.length>150000) throw Error('记录超过 15 万行，请分段回放');
        }
        if(!frames.length) throw Error('未找到有效样本，请核对时间格式');
        return {frames,skipped};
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
        const duration=frames.at(-1).ms;
        const player={ root, file:record.file, aircraft:uav.root, survey, skipped, duration, speed:1, playing:true,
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
                if(time>=duration && !player.busy) player.playing=false;
                const p=frames[index-1], next=frames[index];
                const valid=q=>q && q.fix>=3 && (q.lon||q.lat) && Math.abs(q.lon)<=180 && Math.abs(q.lat)<=90
                    && [q.roll,q.pitch,q.yaw,q.alt].every(Number.isFinite);
                uav.root.visible=!!valid(p) && time-p.ms<2000;
                if(uav.root.visible) {
                    const rad=Math.PI/180;
                    const pose=q=>new T.Quaternion().setFromEuler(new T.Euler(q.pitch*rad,q.roll*rad,-q.yaw*rad,'ZXY'));
                    uav.root.position.copy(project(p.lon,p.lat,p.alt));
                    uav.root.quaternion.copy(pose(p));
                    if(valid(next) && next.ms-p.ms>0 && next.ms-p.ms<=2000 && next.seq===p.seq+1) {
                        const alpha=(time-p.ms)/(next.ms-p.ms);
                        const end=project(next.lon,next.lat,next.alt);
                        if(end.distanceTo(uav.root.position)<50) {
                            uav.root.position.lerp(end,alpha);
                            uav.root.quaternion.slerp(pose(next),alpha);
                        }
                    }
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
