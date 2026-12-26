// One independently selectable total-field channel. Only OBF passes cross the
// WebEngine boundary. The solver never sees simulation objects or their poses.
(function(global){
    'use strict';
    const post=packet=>console.info('MAGTWIN_TRACK:'+JSON.stringify(packet));
    const headingThreshold=.08;
    const edge='#082539',history='#80ecff',gold='#ffda7c',mint='#77ffcd';

    // Constant-velocity propagation of the paired posterior draws in ENU.
    // For two Gaussian dimensions, the 95% contour has squared radius -2 ln(.05).
    const radius95Squared=-2*Math.log(.05),truthColor='#f7b6ee';
    const unitCircle=Array.from({length:64},(_,i)=>[Math.cos(i*Math.PI/32),Math.sin(i*Math.PI/32)]);
    function uncertainty(cov,dt){
        if(cov?.length!==9 || !cov.every(Number.isFinite))return null;
        const at=i=>cov[i]+dt*(cov[i+3]+dt*cov[i+6]);
        const xx=at(0),xy=at(1),yy=at(2);
        const major=(xx+yy+Math.hypot(xx-yy,2*xy))/2;
        const minor=(xx*yy-xy*xy)/major;
        if(!(major>0 && minor>0 && Number.isFinite(major)))return null;
        return {a:Math.sqrt(radius95Squared*major),b:Math.sqrt(radius95Squared*minor),angle:.5*Math.atan2(2*xy,xx-yy)};
    }
    function drawEllipse(c,project,item,guide){
        const {a,b,angle}=item.ellipse,co=Math.cos(angle),si=Math.sin(angle);
        // Project the contour on the sea plane, not a screen-space oval. Avoid
        // closing a polygon through the camera when a near-plane crossing occurs.
        c.beginPath();
        let complete=true,pen=false;
        for(const [u,v] of unitCircle){
            const q=project({x:item.x+a*co*u-b*si*v,y:item.y+a*si*u+b*co*v});
            if(guide)guide.push(q);
            if(q){
                if(pen)c.lineTo(...q);else c.moveTo(...q);
            }else complete=false;
            pen=!!q;
        }
        if(complete){
            c.closePath();
            c.fillStyle='rgba(93,229,213,.15)';c.fill();
        }
        c.strokeStyle='rgba(6,39,57,.64)';c.lineWidth=3.2;c.stroke();
        c.strokeStyle='#88f4df';c.lineWidth=1.4;c.stroke();
    }

    // Project a short ENU tangent into this view. A heading in world coordinates
    // cannot be used directly on an orbiting, perspective camera.
    function arrow(c,project,point,velocity,end,mini){
        const ahead=project({x:point.x+.1*velocity.vx,y:point.y+.1*velocity.vy});
        if(!ahead)return null;
        const dx=ahead[0]-end[0],dy=ahead[1]-end[1],length=Math.hypot(dx,dy);
        if(!(length>1e-6))return null;
        c.save();
        c.translate(...end);
        c.rotate(Math.atan2(dy,dx));
        // A fixed screen size stays readable even when the survey is zoomed out.
        const tip=mini?35:39;
        c.beginPath();
        c.moveTo(14,-1.5);c.lineTo(tip-10,-1.5);c.lineTo(tip-12,-5.6);
        c.lineTo(tip,0);c.lineTo(tip-12,5.6);c.lineTo(tip-10,1.5);c.lineTo(14,1.5);
        c.closePath();
        c.strokeStyle=edge;c.lineWidth=3.2;c.stroke();
        c.fillStyle=mint;c.fill();
        c.restore();
        return [end[0]+tip*dx/length,end[1]+tip*dy/length];
    }

    // Clip each nearby segment to the caption's padded horizontal strip.
    function overlaps(guide,left,row,width){
        for(let i=1;i<guide.length;i++){
            const a=guide[i-1],b=guide[i];
            if(!a || !b || Math.min(a[1],b[1])>row+12 || Math.max(a[1],b[1])<row-12)continue;
            const xAt=y=>a[0]+(b[0]-a[0])*Math.max(0,Math.min(1,(y-a[1])/(b[1]-a[1])));
            const x1=a[1]===b[1]?a[0]:xAt(row-12),x2=a[1]===b[1]?b[0]:xAt(row+12);
            if(Math.max(x1,x2)>=left-6 && Math.min(x1,x2)<=left+width+6)return true;
        }
        return false;
    }

    function caption(c,x,y,title,speed,guide,offset){
        c.save();
        c.font='600 13px system-ui, sans-serif';
        c.lineJoin='round';c.lineWidth=2.8;c.strokeStyle=edge;c.shadowBlur=0;
        c.textBaseline='middle';c.textAlign='left';
        const value=speed===null?'':speed.toFixed(2)+' m/s';
        const width=text=>c.measureText(text)?.width??text.length*8;
        const gap=9,nameWidth=width(title),total=nameWidth+(value?gap+width(value):0);
        const inset=Math.max(15,offset),right=x+inset,left=x-inset-total;
        const slots=[[right,y-17],[right,y+17],[left,y-17],[left,y+17],
            [right,y-42],[right,y+42],[left,y-42],[left,y+42]];
        const [start,row]=slots.find(([at,h])=>at>=12 && at+total<=innerWidth-12 && !overlaps(guide,at,h,total))
            || [Math.max(12,Math.min(innerWidth-total-12,x-total/2)),y-55];
        function text(label,at,color){
            c.strokeText(label,at,row);
            c.fillStyle=color;c.fillText(label,at,row);
        }
        text(title,start,gold);
        if(value)text(value,start+nameWidth+gap,mint);
        c.restore();
    }
    function create(status,send=post){
        let epoch=0,config='',latest=null,probe,scene,igrf,item,anchor,stopped=false;
        const trail=[],pending=new Map();
        let quietUntil=0,predictionMs=null,transition=null,covariance=null,reference=[];
        const detector=global.MagTwinSignal.detector(peak,sensor);
        function sensor(p){
            const q=p.probes?.[probe==='a'?0:1]??p;
            return {x:q.x,y:q.y,z:q.z,ms:p.ms,recorded:p.recorded,gap:p.gap,
                [probe]:Number.isFinite(q.z)?p[probe]:NaN};
        }
        function peak(event,window){
            // Revisions of one peak have a stable id. Keep the strongest window,
            // including interpolated acquisition times at the 33 spatial knots.
            const samples=window.map(q=>[q.ms??q.point.ms,q.x,q.y,q.z??q.point.z,q.value]);
            pending.set(event.number,samples);
            // Wait two spatial steps for a stronger centre, bounded for slow passes.
            quietUntil=performance.now()+Math.min(1000,Math.max(250,(samples[32][0]-samples[0][0])/16));
            if(pending.size>8)pending.delete(pending.keys().next().value);
        }
        function reset(){
            if(config)send({epoch:++epoch});
            detector.reset();
            trail.length=0;
            pending.clear();
            config='';
            predictionMs=transition=covariance=null;
            reference=[];
            stopped=false;
            latest=anchor=scene=item=null;
        }
        function receive(packet){
            if(!config || packet.epoch!==epoch || !packet.points?.length)return;
            if(trail.length && packet.points.at(-1).id<trail.at(-1).id)return;
            covariance=packet.covariance;
            if(item && Number.isFinite(item.key.ms)){
                const prior=trail.at(-1);
                transition={x:item.x,y:item.y,ms:item.key.ms,start:performance.now(),
                    vx:trail.length>1?prior.vx:0,vy:trail.length>1?prior.vy:0};
            }
            for(const point of packet.points){
                const index=trail.findIndex(p=>p.id===point.id);
                if(index>=0)trail[index]=point;
                else if(!trail.length || point.id>trail.at(-1).id)trail.push(point);
            }
            if(trail.length>128)trail.splice(0,trail.length-128);
            if(!item)item={tracked:true,key:{source:'MC-JRE',id:epoch},channel:probe==='a'?'T₁':'T₂',
                x:trail.at(-1).x,y:trail.at(-1).y};
        }
        function location(q){
            if(scene)return scene.coordinates(q);
            const rad=Math.PI/180,s=Math.sin(anchor.lat*rad);
            const d=1-.0066943799901413165*s*s;
            const n=6378137/Math.sqrt(d),m=n*(1-.0066943799901413165)/d;
            const lon=anchor.lon+(q.x-anchor.x)/(n*Math.max(.00001,Math.cos(anchor.lat*rad))*rad);
            return {lat:anchor.lat+(q.y-anchor.y)/(m*rad),lon:((lon+540)%360)-180};
        }
        function report(text){
            if(status.textContent===text)return;
            status.textContent=text;
            status.dataset.active=String(text==='跟踪');
        }
        function update(state){
            const {settings:o,survey:s,demo}=state, p=s.latest;
            if(!o.mcJre || !p){
                if(config)reset();
                if(o.mcJre)report('待检');
                return null;
            }
            // Recording boundaries start a new survey upstream. Keep the final
            // solution visible after stop until clear, restart or a channel change.
            const key=[o.trackProbe,o.obfScale,o.obfMin,demo?.token,p.source,p.session,p.vector].join('/');
            const history=s.history;
            if(key!==config || (latest && latest!==p && (p.ms<latest.ms ||
                (stopped?p.recorded:history.lastIndexOf(latest)<0)))){
                reset();
                config=key;
                epoch++;
                scene=demo;
                probe=o.trackProbe;
                igrf=global.MagTwinField.model();
            }
            if(latest?.recorded && p.recorded===false)stopped=true;
            if(latest!==p && !stopped){
                // Start with at most the last ~100 s, never a previous recording.
                let data=history;
                if(!latest){
                    let from=history.length-1;
                    while(from>Math.max(0,history.length-2048) && history[from-1].recorded===p.recorded)--from;
                    if(from)data=history.slice(from);
                }
                latest=p;
                if(!anchor && [p.x,p.y,p.lon,p.lat].every(Number.isFinite)){
                    const mid=p.probes?.[0] && p.probes[0].clone().lerp(p.probes[1],.5);
                    anchor={x:mid?.x??p.x,y:mid?.y??p.y,lat:p.lat,lon:p.lon};
                }
                detector.update({history:data,options:{channel:probe}},o);
            }
            const now=performance.now();
            if(anchor && pending.size && (now>=quietUntil || pending.size>1 || demo?.ended)){
                const [id,samples]=pending.entries().next().value;
                pending.delete(id);
                const [,x,y,z]=samples[16],ll=location({x,y});
                const [north,east,down]=igrf.field(ll.lat,ll.lon,z);
                send({epoch,id,samples,earth:[east,north,-down]});
            }
            // Reference data is local to the simulation display. It never
            // participates in OBF detection, association, or solver requests.
            const pin=demo && o.trackCompare && (state.comparePin||demo.target);
            const entry=pin?.userData?.entry;
            reference=entry?global.MagTwinField.referenceTrail(entry,latest.ms/1000):[];
            // The survey clock also stops on pause. Never advance by solver or wall time.
            const paused=state.stale || stopped || !Number.isFinite(p.x) || !Number.isFinite(p.y)
                || !Number.isFinite(latest.ms);
            if(!paused)predictionMs=latest.ms;
            if(!item){report(pending.size?'检测':'待检');return null;}
            const last=trail.at(-1),prior=trail.at(-2);
            const age=Math.max(0,((predictionMs??last.ms)-last.ms)/1000);
            // The old time limit now only changes the badge. A delayed or rejected
            // pass cannot stop the display or feed predictions back into the fit.
            const overdue=prior && age>Math.min(15,(last.ms-prior.ms)/1000);
            const dt=prior?age:0;
            const expired=paused || (!prior && age>30);
            report(expired?'暂停':overdue?'预测':prior?'跟踪':'初估');
            item.x=last.x+last.vx*dt;
            item.y=last.y+last.vy*dt;
            item.key.ms=last.ms+dt*1000;
            item.ellipse=o.trackEllipse?uncertainty(covariance,dt):null;
            item.comparison=null;
            if(entry){
                // Evaluate at the estimate's timestamp, including a paused
                // prediction. Display easing must never affect the error.
                const truth=global.MagTwinField.referenceMotion(entry,item.key.ms/1000);
                item.comparison={truth,
                    position:Math.hypot(item.x-truth.x,item.y-truth.y),
                    velocity:prior?Math.hypot(last.vx-truth.vx,last.vy-truth.vy):null};
            }
            if(transition){
                const t=Math.min(1,(now-transition.start)/320);
                const blend=t*t*(3-2*t);
                // Blend two moving positions evaluated at the same sample time.
                const elapsed=Math.max(0,(item.key.ms-transition.ms)/1000);
                const oldX=transition.x+transition.vx*elapsed,oldY=transition.y+transition.vy*elapsed;
                item.x=oldX+(item.x-oldX)*blend;
                item.y=oldY+(item.y-oldY)*blend;
                if(t===1)transition=null;
            }
            // The initial single pass is position-only in the UI. Use the same
            // low-speed deadband as the model so noise cannot spin the arrow.
            const speed=Math.hypot(last.vx,last.vy);
            item.speed=prior && !expired && Number.isFinite(speed)?speed:null;
            if(prior && speed>headingThreshold)item.heading=Math.atan2(last.vx,last.vy)*180/Math.PI;
            item.predicted=dt>0;
            item.expired=expired;
            item.location=location(item);
            item.demo=!!demo;
            item.file=state.file;
            item.text='MC-JRE · '+item.channel+' · '+(expired?'末次估计':dt?'预测':'估计');
            return item;
        }
        function paint(c,project,mini){
            if(!item && !reference.length)return;
            c.save();
            c.lineJoin=c.lineCap='round';
            c.shadowBlur=0;
            function line(list,color,dashed){
                c.beginPath();
                let pen=false;
                for(const q of list){
                    if(q){if(pen)c.lineTo(...q);else c.moveTo(...q);}
                    pen=!!q;
                }
                if(dashed)c.setLineDash([6,4]);
                c.lineWidth=5;c.strokeStyle=edge;c.stroke();
                c.lineWidth=2.4;c.strokeStyle=color;c.stroke();
                c.setLineDash([]);
            }
            if(reference.length>1)line(reference.map(project),truthColor,true);
            if(!item){c.restore();return;}
            if(item.expired)c.globalAlpha*=.58;
            const guide=mini?null:[];
            if(item.ellipse)drawEllipse(c,project,item,guide);
            const points=trail.map(project),end=project(item);
            if(item.comparison){
                const truth=project(item.comparison.truth);
                if(truth){
                    if(end && !transition){
                        c.setLineDash([2,4]);c.strokeStyle=truthColor;c.lineWidth=1.5;
                        c.beginPath();c.moveTo(...truth);c.lineTo(...end);c.stroke();c.setLineDash([]);
                    }
                    const r=mini?13:12;
                    guide?.push(null,[truth[0]-r,truth[1]],[truth[0]+r,truth[1]]);
                    c.beginPath();c.arc(...truth,r,0,2*Math.PI);
                    c.strokeStyle=edge;c.lineWidth=4;c.stroke();
                    c.strokeStyle=truthColor;c.lineWidth=2.2;c.stroke();
                }
            }
            if(transition && !item.predicted)points[points.length-1]=end;
            line(points,history,false);
            if(item.predicted)line([points.at(-1),end],gold,true);
            for(const q of points)if(q){
                c.beginPath();c.arc(...q,mini?4.5:3.8,0,2*Math.PI);
                c.fillStyle=history;c.fill();
                c.strokeStyle=edge;c.lineWidth=3.8;c.stroke();
                c.strokeStyle=gold;c.lineWidth=1.5;c.stroke();
            }
            let tip=null;
            if(end){
                if(item.speed>headingThreshold)tip=arrow(c,project,item,trail.at(-1),end,mini);
                c.translate(...end);c.rotate(Math.PI/4);
                const r=mini?7:6;
                c.fillStyle=edge;c.fillRect(-r,-r,2*r,2*r);
                c.lineWidth=5;c.strokeStyle=edge;c.strokeRect(-r,-r,2*r,2*r);
                c.lineWidth=2.6;c.strokeStyle=gold;c.strokeRect(-r,-r,2*r,2*r);
                c.fillStyle=history;c.fillRect(-2.5,-2.5,5,5);
            }
            c.restore();
            if(!mini)return [...guide,null,...points.slice(-8),end,tip];
        }
        return {update,receive,paint,reset};
    }
    global.MagTwinTrack=Object.freeze({create,caption,uncertainty});
})(window);
