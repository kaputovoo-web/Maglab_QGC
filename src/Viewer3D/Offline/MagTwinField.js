// IAGA IGRF-14, doi:10.5281/zenodo.14012302. Offline 2025 & 2030 SHC
// columns from ppigrf 2.1.0, reorganized by degree/order. Units are nT.
/*
MIT License

Copyright (c) 2021 Karl M. Laundal

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
*/
(function(global){
    'use strict';
    // n, m, g2025, h2025, g2030, h2030
    const coefficients=[
        [1,0,-29350,-29350,-29287,-29287],
        [1,1,-1410.3,4545.5,-1360.3,4438],
        [2,0,-2556.2,-2556.2,-2612.2,-2612.2],
        [2,1,2950.9,-3133.6,2924.4,-3270.1],
        [2,2,1648.7,-814.2,1607.2,-869.7],
        [3,0,1360.9,1360.9,1353.4,1353.4],
        [3,1,-2404.2,-56.9,-2426.2,-37.9],
        [3,2,1243.8,237.6,1245.8,236.6],
        [3,3,453.4,-549.6,375.4,-569.1],
        [4,0,894.7,894.7,886.2,886.2],
        [4,1,799.6,278.6,788.1,272.1],
        [4,2,55.8,-134,26.8,-113.5],
        [4,3,-281.1,212,-254.1,220],
        [4,4,12,-375.4,-22,-395.9],
        [5,0,-232.9,-232.9,-229.9,-229.9],
        [5,1,369,45.3,375.5,42.8],
        [5,2,187.2,220,187.2,230.5],
        [5,3,-138.7,-122.9,-135.2,-120.4],
        [5,4,-141.9,42.9,-130.4,51.4],
        [5,5,20.9,106.2,25.9,115.7],
        [6,0,64.3,64.3,63.3,63.3],
        [6,1,63.8,-18.4,62.3,-16.9],
        [6,2,76.7,16.8,80.7,8.8],
        [6,3,-115.7,48.9,-109.7,46.9],
        [6,4,-40.9,-59.8,-44.9,-55.8],
        [6,5,14.9,10.9,16.9,14.4],
        [6,6,-60.8,72.8,-56.3,77.3],
        [7,0,79.6,79.6,79.1,79.1],
        [7,1,-76.9,-48.9,-77.4,-45.9],
        [7,2,-8.8,-14.4,-9.3,-11.9],
        [7,3,59.3,-1,61.8,-4.5],
        [7,4,15.8,23.5,15.3,23.5],
        [7,5,2.5,-7.4,-1.5,-11.9],
        [7,6,-11.2,-25.1,-15.2,-22.6],
        [7,7,14.3,-2.2,18.8,-3.7],
        [8,0,23.1,23.1,22.6,22.6],
        [8,1,10.9,7.2,11.9,5.7],
        [8,2,-17.5,-12.6,-17.5,-10.6],
        [8,3,2,11.5,4,10],
        [8,4,-21.8,-9.7,-22.3,-7.7],
        [8,5,16.9,12.7,18.4,10.2],
        [8,6,14.9,0.7,15.4,-2.3],
        [8,7,-16.8,-5.2,-16.8,-3.7],
        [8,8,1,3.9,2.5,4.9],
        [9,0,4.7,4.7,4.7,4.7],
        [9,1,8,-24.8,8,-24.8],
        [9,2,3,12.1,3,12.1],
        [9,3,-0.2,8.3,-0.2,8.3],
        [9,4,-2.5,-3.4,-2.5,-3.4],
        [9,5,-13.1,-5.3,-13.1,-5.3],
        [9,6,2.4,7.2,2.4,7.2],
        [9,7,8.6,-0.6,8.6,-0.6],
        [9,8,-8.7,0.8,-8.7,0.8],
        [9,9,-12.8,9.8,-12.8,9.8],
        [10,0,-1.3,-1.3,-1.3,-1.3],
        [10,1,-6.4,3.3,-6.4,3.3],
        [10,2,0.2,0.1,0.2,0.1],
        [10,3,2,2.5,2,2.5],
        [10,4,-1,5.4,-1,5.4],
        [10,5,-0.5,-9,-0.5,-9],
        [10,6,-0.9,0.4,-0.9,0.4],
        [10,7,1.5,-4.2,1.5,-4.2],
        [10,8,0.9,-3.8,0.9,-3.8],
        [10,9,-2.6,0.9,-2.6,0.9],
        [10,10,-3.9,-9,-3.9,-9],
        [11,0,3,3,3,3],
        [11,1,-1.4,0,-1.4,0],
        [11,2,-2.5,2.8,-2.5,2.8],
        [11,3,2.4,-0.6,2.4,-0.6],
        [11,4,-0.6,0.1,-0.6,0.1],
        [11,5,0,0.5,0,0.5],
        [11,6,-0.6,-0.3,-0.6,-0.3],
        [11,7,-0.1,-1.2,-0.1,-1.2],
        [11,8,1.1,-1.7,1.1,-1.7],
        [11,9,-1,-2.9,-1,-2.9],
        [11,10,-0.1,-1.8,-0.1,-1.8],
        [11,11,2.6,-2.3,2.6,-2.3],
        [12,0,-2,-2,-2,-2],
        [12,1,-0.1,-1.2,-0.1,-1.2],
        [12,2,0.4,0.6,0.4,0.6],
        [12,3,1.2,1,1.2,1],
        [12,4,-1.2,-1.5,-1.2,-1.5],
        [12,5,0.6,0,0.6,0],
        [12,6,0.5,0.6,0.5,0.6],
        [12,7,0.5,-0.2,0.5,-0.2],
        [12,8,-0.1,0.8,-0.1,0.8],
        [12,9,-0.5,0.1,-0.5,0.1],
        [12,10,-0.2,-0.9,-0.2,-0.9],
        [12,11,-1.2,0.1,-1.2,0.1],
        [12,12,-0.7,0.2,-0.7,0.2],
        [13,0,0.2,0.2,0.2,0.2],
        [13,1,-0.9,-0.9,-0.9,-0.9],
        [13,2,0.6,0.7,0.6,0.7],
        [13,3,0.7,1.2,0.7,1.2],
        [13,4,-0.2,-0.3,-0.2,-0.3],
        [13,5,0.5,-1.3,0.5,-1.3],
        [13,6,0.1,-0.1,0.1,-0.1],
        [13,7,0.7,0.2,0.7,0.2],
        [13,8,0,-0.2,0,-0.2],
        [13,9,0.3,0.5,0.3,0.5],
        [13,10,0.2,0.6,0.2,0.6],
        [13,11,0.4,-0.6,0.4,-0.6],
        [13,12,-0.5,-0.3,-0.5,-0.3],
        [13,13,-0.4,-0.5,-0.4,-0.5],
    ];
    const day0=Date.UTC(2025,0,1), day1=Date.UTC(2030,0,1);
    const rad=Math.PI/180;
    function model(date=Date.now()){
        const epoch=Math.max(day0,Math.min(day1,+date)), fraction=(epoch-day0)/(day1-day0);
        if(!Number.isFinite(epoch))throw Error('地磁历元无效');
        const stride=14,P=new Float64Array(196),dP=new Float64Array(196);
        const g=new Float64Array(196),h=new Float64Array(196);
        // Fold Schmidt semi-normalization into the coefficients just once.
        for(const [n,m,a,b,c,d] of coefficients){
            let scale=m?2:1;
            for(let i=n-m+1;i<=n+m;i++)scale/=i;
            g[stride*n+m]=(a+fraction*(c-a))*Math.sqrt(scale);
            h[stride*n+m]=(b+fraction*(d-b))*Math.sqrt(scale);
        }
        P[0]=1;
        const cosM=new Float64Array(stride),sinM=new Float64Array(stride);
        function field(lat,lon,altitude){
            // WGS84 geodetic degrees/metres to geocentric colatitude and radius (km).
            const phi=lat*rad,e2=.0066943799901413165;
            const N=6378.137/Math.sqrt(1-e2*Math.sin(phi)**2),height=altitude*.001;
            const x=(N+height)*Math.cos(phi),z=(N*(1-e2)+height)*Math.sin(phi);
            const radius=Math.hypot(x,z),delta=phi-Math.atan2(z,x);
            const s=Math.max(1e-10,x/radius),c=z/radius;
            for(let m=0;m<stride;m++){
                cosM[m]=Math.cos(m*lon*rad);
                sinM[m]=Math.sin(m*lon*rad);
            }
            const ratio=6371.2/radius;
            let power=ratio*ratio,north=0,east=0,down=0;
            for(let n=1;n<stride;n++){
                power*=ratio;
                for(let m=0;m<=n;m++){
                    const i=n*stride+m,j=i-stride,k=j-stride,odd=2*n-1;
                    if(m===n){
                        P[i]=odd*s*P[j-1];
                        dP[i]=odd*(c*P[j-1]+s*dP[j-1]);
                    }else{
                        P[i]=(odd*c*P[j]-(n>1?(n+m-1)*P[k]:0))/(n-m);
                        dP[i]=(odd*(c*dP[j]-s*P[j])-(n>1?(n+m-1)*dP[k]:0))/(n-m);
                    }
                    const v=power*(g[i]*cosM[m]+h[i]*sinM[m]);
                    north+=v*dP[i];
                    east+=power*m*(g[i]*sinM[m]-h[i]*cosM[m])*P[i]/s;
                    down-=(n+1)*v*P[i];
                }
            }
            return [north*Math.cos(delta)+down*Math.sin(delta),east,down*Math.cos(delta)-north*Math.sin(delta)];
        }
        return {field,epoch};
    }

    // Effective isotropic volume susceptibility in SI. The signed remanent
    // moment is already in geographic NED, independent of the mesh heading.
    function moment(selection,background){
        const rem=selection.momentNED||[0,0,0];
        const factor=selection.chi*selection.volume*1e-9/(4*Math.PI*1e-7);
        return rem.map((v,i)=>v+factor*background[i]);
    }
    function dipole([n,e,d],north,east,down){
        const r2=north*north+east*east+down*down;
        if(r2<1e-12)throw Error('探头与磁源重合');
        const k=100/(r2*Math.sqrt(r2)),q=3*(north*n+east*e+down*d)/r2;
        return [k*(q*north-n),k*(q*east-e),k*(q*down-d)];
    }
    // Smooth, repeatable course changes. Integrate each constant-turn arc exactly,
    // so the preview, the 20 Hz samples and animation share a clock-independent path.
    const paths=new WeakMap();
    function wandering(entry,time){
        const s=entry.selection,initial=(s.yaw||0)*rad,span=12;
        const course=i=>initial+(i===0?0:.77*Math.sin(i*1.83+(entry.id??1))+.48*Math.sin(i*.79));
        let track=paths.get(entry);
        if(!track || track.initial!==initial || track.speed!==s.speed){
            track={initial,speed:s.speed,points:[{x:0,y:0,yaw:initial}]};
            paths.set(entry,track);
        }
        const extend=(i,t)=>{
            const a=track.points[i],half=(course(i+1)-a.yaw)*t/(2*span);
            const d=s.speed*t*(Math.abs(half)<1e-9?1:Math.sin(half)/half);
            return {x:a.x+d*Math.sin(a.yaw+half),y:a.y+d*Math.cos(a.yaw+half),yaw:a.yaw+2*half};
        };
        const i=Math.floor(time/span);
        while(track.points.length<=i)track.points.push(extend(track.points.length-1,span));
        return extend(i,time-i*span);
    }
    // Track arrays are replaced on edit. The preview and live sampler use
    // the same distance lookup, independent of frame rate or sampling order.
    const lengths=new WeakMap();
    function trackLengths(s){
        let cumulative=lengths.get(s.track);
        if(!cumulative){
            cumulative=[0];
            let x=0,y=0;
            for(const [u,v] of s.track){
                cumulative.push(cumulative.at(-1)+Math.hypot(u-x,v-y));
                x=u;y=v;
            }
            lengths.set(s.track,cumulative);
        }
        return cumulative;
    }
    function alongTrack(s,travel){
        const cumulative=trackLengths(s),total=cumulative.at(-1);
        const phase=s.shuttle?travel%(2*total):Math.min(travel,total);
        const reverse=s.shuttle && phase>=total;
        const distance=reverse?2*total-phase:phase;
        let lo=0,hi=s.track.length-1;
        while(lo<hi){
            const mid=(lo+hi)>>1;
            if(cumulative[mid+1]<distance || (!reverse && cumulative[mid+1]===distance))lo=mid+1;
            else hi=mid;
        }
        const a=lo?s.track[lo-1]:[0,0],b=s.track[lo];
        const u=(distance-cumulative[lo])/(cumulative[lo+1]-cumulative[lo]);
        const dx=b[0]-a[0],dy=b[1]-a[1];
        return {x:a[0]+dx*u,y:a[1]+dy*u,yaw:Math.atan2(dx,dy)+(reverse?Math.PI:0)};
    }
    function sourcePosition(entry,time){
        const {xy,selection:s}=entry,travel=s.speed*time,angle=(s.yaw||0)*rad;
        const path=s.motion==='drawn'?alongTrack(s,travel):
            s.motion==='wander' && s.speed?wandering(entry,time):
            {x:travel*Math.sin(angle),y:travel*Math.cos(angle),yaw:angle};
        const z=s.downSpeed && (s.kind==='submarine'||global.MagTwinTargets?.isSubmersible(s.kind,s.motionCategory))
            ? -Math.max(.001,Math.min(120,s.depth+s.downSpeed*time)):-(s.depth??0);
        return {x:xy[0]+path.x,y:xy[1]+path.y,z,heading:path.yaw/rad};
    }
    // Evaluation only. The instantaneous tangent is the same one used for
    // heading, including a shuttle reversal or a stop at a hand-drawn endpoint.
    function referenceMotion(entry,time){
        const s=entry.selection,q=sourcePosition(entry,time);
        const stopped=s.motion==='drawn' && !s.shuttle && s.speed*time>=trackLengths(s).at(-1);
        const speed=stopped?0:s.speed;
        return {x:q.x,y:q.y,vx:speed*Math.sin(q.heading*rad),vy:speed*Math.cos(q.heading*rad)};
    }
    function referenceTrail(entry,time){
        const s=entry.selection,[x,y]=entry.xy,points=[{x,y}];
        if(!s.speed || time<=0)return points;
        if(s.motion==='drawn'){
            // Retracing the same polyline must not darken the line on each lap.
            const distances=trackLengths(s);
            for(let i=0;i<s.track.length && distances[i+1]<=time*s.speed;i++){
                const [dx,dy]=s.track[i];
                points.push({x:x+dx,y:y+dy});
            }
            if(time*s.speed>=distances.at(-1))return points;
        }else if(s.motion==='wander'){
            const step=Math.max(1,Math.ceil(time/512));
            for(let t=step;t<time;t+=step)points.push(sourcePosition(entry,t));
        }
        points.push(sourcePosition(entry,time));
        return points;
    }
    function create(coordinates,date){
        const igrf=model(date);
        function background(point){
            const ll=coordinates(point);
            return igrf.field(ll.lat,ll.lon,point.z);
        }
        function sample(probes,entries,time){
            const fields=probes.map(background);
            const reference=fields.map(v=>Math.hypot(...v));
            for(const entry of entries){
                const pos=sourcePosition(entry,time),m=moment(entry.selection,background(pos));
                for(let i=0;i<probes.length;i++){
                    const p=probes[i];
                    const b=dipole(m,p.y-pos.y,p.x-pos.x,pos.z-p.z);
                    for(let j=0;j<3;j++)fields[i][j]+=b[j];
                }
            }
            const a=Math.hypot(...fields[0]),b=Math.hypot(...fields[1]);
            return {a,b,axes:fields.flat(),vector:true,aResidual:a-reference[0],bResidual:b-reference[1]};
        }
        return {sample,background,epoch:igrf.epoch};
    }
    global.MagTwinField=Object.freeze({model,create,sourcePosition,referenceMotion,referenceTrail,moment,dipole});
})(window);
