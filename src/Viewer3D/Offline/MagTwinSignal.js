// Offline single-track signal processing. Distances in metres, field in nT.
(function(global){
    'use strict';
    const obfColor='#d1acff';
    const half=16, count=2*half+1;
    const dot=(a,b)=>{let sum=0;for(let i=0;i<count;i++)sum+=a[i]*b[i];return sum;};
    // Dipole span (Appl. Sci. 14, 902, eq. 6). Orthogonalize on our actual
    // finite grid after projecting out a constant and a linear background.
    const basis=[];
    for(const fn of [u=>1,u=>u,...[0,1,2].map(k=>u=>u**k/(1+u*u)**2.5)]){
        const v=Float64Array.from({length:count},(_,i)=>fn((i-half)*2/half));
        for(const b of basis){
            const d=dot(v,b);
            for(let i=0;i<count;i++)v[i]-=d*b[i];
        }
        const norm=Math.sqrt(dot(v,v));
        basis.push(v.map(x=>x/norm));
    }
    function detector(onPeak,probe){
        const window=[], values=new Float64Array(count), events=[];
        let config, last, anchor, next, active, serial, position, bestAt, rank;
        function split(){
            window.length=0;
            anchor=active=null;
            next=position=0;
        }
        function reset(){
            config=last=null;
            events.length=serial=0;
            split();
        }
        function evaluate(scale,min){
            position+=scale/8;
            const start=window[0],end=window[count-1];
            if(Math.hypot(end.x-start.x,end.y-start.y)<3.7*scale){active=null;return;}
            for(let i=0;i<count;i++)values[i]=window[i].value-start.value;
            // Reject switch steps and isolated impulses. A resolved dipole spreads
            // its slope across several of the eight samples per scale length.
            let largest=0,variation=0;
            for(let i=1;i<count;i++){
                const delta=Math.abs(values[i]-values[i-1]);
                largest=Math.max(largest,delta);
                variation+=delta;
            }
            if(largest>.4*variation)return;
            const total=dot(values,values)-dot(values,basis[0])**2-dot(values,basis[1])**2;
            const energy=dot(values,basis[2])**2+dot(values,basis[3])**2+dot(values,basis[4])**2;
            const amplitude=Math.sqrt(energy/count);
            if(!(amplitude>=min && total>0 && energy>=.65*total))return;
            // A single dipole also excites the edges of the sliding window.
            // Suppress side lobes near the best centre, allowing for sampling jitter.
            if(!active || position-bestAt>2.5*scale){
                active={number:++serial,obf:true};
                rank=0;
                events.push(active);
                if(events.length>16)events.shift();
            }
            const score=Math.min(1,energy/total), strength=amplitude*score**4;
            if(strength>rank){
                bestAt=position;
                rank=strength;
                // Only the centre's nearest real sample is eligible for review.
                Object.assign(active,{point:window[half].point,amplitude,score,scale});
                if(onPeak)onPeak(active,window);
            }
        }
        function update(s,o){
            const data=s.history, scale=Math.max(3,Math.min(40,o.obfScale)), step=scale/8;
            const key=[s.options.channel,scale,o.obfMin].join('/');
            if(config!==key || !data.length || (last && data[data.length-1].ms<last.ms))reset();
            if(!data.length || data[data.length-1]===last)return events;
            let index=last?data.lastIndexOf(last):-1;
            if(index<0)reset();
            config=key;
            for(++index;index<data.length;index++){
                const source=data[index],p=probe?probe(source):source,value=p[s.options.channel];
                if(p.gap || (last && (p.ms-last.ms>2000 || p.ms<last.ms || p.recorded!==last.recorded)))split();
                last=source;
                if(![p.x,p.y,value].every(Number.isFinite)){split();continue;}
                // Reject discontinuities and avoid integrating stationary jitter.
                const distance=anchor?Math.hypot(p.x-anchor.x,p.y-anchor.y):0;
                if(anchor && (distance>scale || p.ms-anchor.point.ms>2000))split();
                if(!anchor){
                    anchor={point:p,value,x:p.x,y:p.y};
                    window.push(anchor);
                    next=step;
                    continue;
                }
                if(distance<Math.min(.25,step*.25))continue;
                while(next<=distance){
                    const t=next/distance;
                    const sample={point:t<.5?anchor.point:p,value:anchor.value+t*(value-anchor.value),
                        x:anchor.x+t*(p.x-anchor.x),y:anchor.y+t*(p.y-anchor.y)};
                    if(onPeak){
                        sample.ms=anchor.point.ms+t*(p.ms-anchor.point.ms);
                        sample.z=anchor.point.z+t*(p.z-anchor.point.z);
                    }
                    window.push(sample);
                    if(window.length===count){
                        evaluate(scale,o.obfMin);
                        window.shift();
                    }
                    next+=step;
                }
                next-=distance;
                anchor={point:p,value,x:p.x,y:p.y};
            }
            while(events.length && (events[0].point.ms<data[0].ms || events[0].point.seq<data[0].seq))events.shift();
            return events;
        }
        return {update,reset};
    }

    function scope(el,map){
        const panel=el('signal'), canvas=el('waveform'), button=el('signalToggle');
        let markers=[],hover=null;
        function highlight(peak){
            if(hover===peak)return;
            hover=peak;
            map?.hoverPeak(peak?.point);
            canvas.style.cursor=peak?'pointer':'default';
            canvas.title=peak?'OBF #'+String(peak.number).padStart(2,'0'):'';
        }
        function hit(e){
            const rect=canvas.getBoundingClientRect();
            const x=(e.clientX-rect.left)*canvas.clientWidth/rect.width;
            let distance=9,closest=null;
            for(const mark of markers){
                const d=Math.abs(mark.x-x);
                if(d<distance){closest=mark.peak;distance=d;}
            }
            return closest;
        }
        canvas.onpointermove=e=>highlight(hit(e));
        canvas.onpointerleave=()=>highlight(null);
        canvas.onclick=e=>{const peak=hit(e);if(peak)map.inspectPeak(peak);};
        let previous=null, key='', lastDraw=-Infinity;
        function text(id,value){
            const node=el(id);
            if(node.textContent!==value)node.textContent=value;
        }
        function draw(state){
            const s=state.survey, o=state.settings, p=s.latest;
            panel.hidden=!o.signal || !p || o.style==='natural';
            if(panel.hidden || o.signalSmall){
                markers=[];highlight(null);
                previous=null;key='';
            }
            if(panel.hidden)return;
            const small=o.signalSmall;
            panel.classList.toggle('small',small);
            panel.classList.toggle('withLegend',o.legend);
            button.title=small?'展开信号窗':'收起信号窗';
            button.setAttribute('aria-label',button.title);
            button.setAttribute('aria-expanded',String(!small));
            if(small)return;
            const seconds=o.signalSeconds;
            text('signalSeconds',seconds+' s');
            const reading=s.value(p);
            text('signalValue',s.label+'  '+(state.stale?'断流':Number.isFinite(reading)?reading.toFixed(2)+' '+state.unit:'—'));
            const w=canvas.clientWidth,h=canvas.clientHeight;
            if(!w || !h){markers=[];highlight(null);previous=null;key='';return;}
            const dpr=Math.min(2,global.devicePixelRatio||1);
            const peaks=o.detectorEnabled!==false && o.peaks && o.detector==='obf' && map?map.signalPeaks():[];
            const editing=map?.editingKey();
            if(hover && !peaks.includes(hover))highlight(null);
            const stamp=[w,h,dpr,s.options.channel,seconds,s.baseline(),o.detectorEnabled,o.detector,o.peaks,o.obfScale,
                o.obfMin,editing?.seq,hover?.number,peaks.at(-1)?.point.seq].join('/');
            const now=performance.now();
            if(stamp===key && (p===previous || now-lastDraw<95))return;
            previous=p;key=stamp;lastDraw=now;
            if(canvas.width!==Math.round(w*dpr)||canvas.height!==Math.round(h*dpr)){
                canvas.width=Math.round(w*dpr);canvas.height=Math.round(h*dpr);
            }
            const c=canvas.getContext('2d');
            c.setTransform(dpr,0,0,dpr,0,0);
            c.clearRect(0,0,w,h);
            markers=[];
            const data=s.history, start=p.ms-seconds*1000;
            let i=data.length,low=Infinity,high=-Infinity;
            while(i && data[i-1].ms>=start){
                const v=s.value(data[--i]);
                if(Number.isFinite(v)){low=Math.min(v,low);high=Math.max(v,high);}
            }
            if(!Number.isFinite(low)){text('signalSpan','—');return;}
            const mid=(high+low)/2, span=Math.max(high-low,.1);
            c.lineWidth=1;c.strokeStyle='#ccf7ff38';c.beginPath();
            for(let k=0;k<5;k++){const x=(w-1)*k/4+.5;c.moveTo(x,0);c.lineTo(x,h);}
            c.moveTo(0,h/2);c.lineTo(w,h/2);c.stroke();
            c.strokeStyle='#61f3db';c.lineWidth=1.45;c.lineJoin='round';c.beginPath();
            let pen=false;
            for(;i<data.length;i++){
                const q=data[i],v=s.value(q);
                if(!Number.isFinite(v)){pen=false;continue;}
                const x=(w-2)*(q.ms-start)/(seconds*1000)+1,y=h/2-(h-6)*(v-mid)/span;
                if(!pen||q.gap)c.moveTo(x,y);else c.lineTo(x,y);
                pen=true;
            }
            c.stroke();
            for(const peak of peaks){
                const q=peak.point,v=s.value(q);
                if(q.ms<start || q.ms>p.ms || !Number.isFinite(v))continue;
                const x=(w-2)*(q.ms-start)/(seconds*1000)+1,y=h/2-(h-6)*(v-mid)/span;
                const active=hover===peak || editing===q;
                markers.push({x,peak});
                c.fillStyle=active?'#fff':obfColor;
                c.strokeStyle=active?'#fff':obfColor+'a0';c.lineWidth=1;
                c.beginPath();c.moveTo(x,0);c.lineTo(x,h);c.stroke();
                c.beginPath();c.arc(x,y,active?4:3,0,Math.PI*2);c.fill();
                if(active){
                    c.font='600 10px system-ui';c.textAlign=x>w-48?'right':'left';
                    c.fillText('#'+String(peak.number).padStart(2,'0'),x+(x>w-48?-6:6),12);
                }
            }
            text('signalSpan','Δ '+(high-low).toFixed(2));
        }
        return {draw};
    }
    global.MagTwinSignal=Object.freeze({detector,scope,obfColor});
})(window);
