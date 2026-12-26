// Isolated synthetic survey from MagTwin_3D.html. All positions are local,
// never geographic observations. Nothing here writes Vehicle or probe data.
(function (global) {
    'use strict';
    const rad=Math.PI/180;
    function flight(plan,route){
        const total=route.at(-1).distance, speed=plan.speed;
        function position(d) {
            d=Math.max(0,Math.min(total,d));
            let lo=0,hi=route.length-1;
            while(lo+1<hi){
                const mid=(lo+hi)>>1;
                if(route[mid].distance<d)lo=mid;else hi=mid;
            }
            const a=route[lo],b=route[hi];
            // Follow exact arcs between the preview vertices to avoid heading steps.
            if(b.arc)return global.MagTwinPlan.arcPosition(b.arc,d);
            const u=(d-a.distance)/(b.distance-a.distance);
            return {x:a.x+(b.x-a.x)*u,y:a.y+(b.y-a.y)*u};
        }
        return t=>{
            const d=t*speed,{x,y}=position(d);
            const delta=Math.min(.7,speed*.15),a=position(d-delta),b=position(d+delta);
            const yaw=-Math.atan2(b.x-a.x,b.y-a.y);
            const turn=Math.atan2(b.x-x,b.y-y)-Math.atan2(x-a.x,y-a.y);
            const roll=(d>delta && d<total-delta?Math.sin(turn)*.6:0)+.025*Math.sin(t*.97);
            return {x,y,z:plan.altitude,yaw,roll};
        };
    }

    // Shared by live simulation and the per-source strength preview.
    function sampler(T,plan,route){
        const {coordinates}=global.MagTwinPlan.frame(plan);
        const field=global.MagTwinField.create(coordinates), pose=flight(plan,route);
        const attitude=new T.Quaternion(),euler=new T.Euler(),origin=new T.Vector3();
        const wingMounts=plan.airframe==='Q3000'?plan.wingMounts:null;
        function read(seq,entries=plan.targets){
            const t=seq/20,p=pose(t);
            attitude.setFromEuler(euler.set(-.05,p.roll,p.yaw,'ZXY'));
            const probes=global.MagTwinModels.probes(T,origin.set(p.x,p.y,p.z),attitude,wingMounts);
            return {seq,ms:seq*50,lon:p.x,lat:p.y,alt:p.z,wingMounts,
                ...field.sample(probes,entries,t),fix:3,yaw:-p.yaw/rad,
                pitch:-.05/rad,roll:p.roll/rad,source:'DEMO'};
        }
        return {read,pose,duration:route.at(-1).distance/plan.speed};
    }
    // One magnetic source only, including the differential channel's Earth gradient.
    // Yield between small batches. A long route is bounded and marked approximate.
    function* response(T,plan,entry,limit=12000,route){
        route??=global.MagTwinPlan.route(plan);
        if(route.length<2)return null;
        const {read,pose,duration}=sampler(T,plan,route);
        const last=Math.floor(duration*20+1e-8), end=Math.min(last,limit);
        const sequence=i=>Math.round(i*last/Math.max(1,end));
        const values=[[],[],[]], sources=[entry];
        for(let i=0;i<=end;i++){
            const q=read(sequence(i),sources);
            values[0].push(q.aResidual);
            values[1].push(q.bResidual);
            values[2].push(q.a-q.b);
            // Finish a drag preview in one frame, before another move cancels it.
            if(end>240 && i%128===127)yield;
        }
        return {values,approximate:end<last,pose,timeAt:i=>sequence(i)/20};
    }
    let serial=0;
    function create(THREE, scene, release, ocean, plan=global.MagTwinPlan.load(), bridge=false, autoSave=false) {
        const root = new THREE.Group();
        root.name = 'Marine_DEMO';
        let uav, survey, token=0, ended=false, finishRun=null;
        const notify=(action,payload='')=>{
            if(bridge)console.info('MAGTWIN_SIM:'+token+':'+action+':'+payload);
        };
        function dispose() {
            if(autoSave && !ended)finishRun?.();
            if(token)notify('discard');
            if (survey) survey.dispose();
            if (uav) uav.dispose();
            release(root);
        }
        try {
            const route=global.MagTwinPlan.route(plan);
            if(route.length<2)throw Error('航线至少需要两个不同的位置');
            const {coordinates,local}=global.MagTwinPlan.frame(plan);
            const {read,pose:sample,duration}=sampler(THREE,plan,route);
            const path=new THREE.Line(new THREE.BufferGeometry().setFromPoints(route),
                new THREE.LineDashedMaterial({color:0x92e8ff,dashSize:2,gapSize:1,transparent:true,opacity:.65}));
            path.name='SimulationRoute';
            path.computeLineDistances();
            root.add(path);
            const targets=plan.targets.map(entry=>{
                const pin=new THREE.Group();
                pin.name='DemoAnomaly';
                pin.userData.label=global.MagTwinPlan.label(entry.id);
                pin.userData.entry=entry;
                root.add(pin);
                return pin;
            });
            const target=targets.find(t=>t.userData.entry.id===plan.focusId)||targets[0];
            const wing=plan.airframe==='Q3000';
            uav=(wing?global.QuadPlane3000:global.MagTwinModels).createVehicle(THREE);
            uav.root.userData.airframe=plan.airframe;
            if(wing)uav.setFlightState(4); // Synthetic fixed-wing cruise, no Vehicle attached.
            root.add(uav.root);
            survey = global.MagTwinSurvey.create(THREE, root, (x, y, z) => ({ x, y, z }), () => ocean.surfaceZ, true);
            scene.add(root);
            let elapsed = 0, count = 0;
            const batch=[];
            function flush(){
                if(!batch.length)return;
                notify('rows',JSON.stringify(batch));
                batch.length=0;
            }
            function begin(){
                elapsed=count=batch.length=0;
                ended=false;
                token=++serial;
                notify('begin');
                step(0);
            }
            function finish(){
                if(ended)return;
                ended=true;
                flush();
                survey.tick(elapsed*1000,true);
                notify(autoSave?'record':'finish',count);
            }
            function editTarget(pin,selection){
                if(!targets.includes(pin))return;
                if(autoSave && !ended)finish();
                pin.userData.entry.selection=selection;
                // Never paint the previous source configuration into the new survey.
                survey.reset();
                begin();
            }
            function step(dt) {
                if(ended)return elapsed*1000;
                elapsed=Math.min(duration,elapsed+dt);
                while(count<=Math.floor(elapsed*20+1e-8)){
                    const p=read(count++);
                    survey.append([p]);
                    if(bridge){
                        const ll=coordinates({x:p.lon,y:p.lat});
                        batch.push([p.seq,ll.lon,ll.lat,p.alt,...p.axes,p.roll,p.pitch,p.yaw]);
                        if(batch.length===20)flush();
                    }
                }
                const pose = sample(elapsed);
                uav.root.position.set(pose.x, pose.y, pose.z);
                uav.root.rotation.set(-0.05, pose.roll, pose.yaw, 'ZXY');
                uav.tick(dt, true, true);
                for(const pin of targets){
                    const p=global.MagTwinField.sourcePosition(pin.userData.entry,elapsed);
                    pin.userData.source=p;
                    pin.position.set(p.x,p.y,.12);
                }
                if(elapsed>=duration)finish();
                return elapsed*1000;
            }
            begin();
            finishRun=finish;
            return { targets, target, editTarget, path, route, plan, coordinates, aircraft: uav.root, survey, step, dispose,
                finish, autoSave, get ended(){return ended;}, get token(){return token;},
                project(lon,lat,z){const [x,y]=local(lon,lat);return {x,y,z};},
                get time() { return elapsed*1000; } };
        } catch (error) {
            dispose();
            throw error;
        }
    }
    global.MagTwinMarine = Object.freeze({ create, sampler, response });
})(window);
