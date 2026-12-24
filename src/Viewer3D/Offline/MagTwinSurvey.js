// Incremental display of receiver samples. All horizontal distances are local metres.
// Live and synthetic data have separate instances, buffers and time bases.
(function (global) {
    'use strict';
    const side=128, tileLimit=16, historyLimit=16384, gapMs=2000;
    const charts=global.MagTwinCharts;
    // Mirror Handle.cpp on the ENU footprint. The grid covers the entire
    // measurement extent; its allocation depends on resolution, not line spacing.
    // Self-contained so that the browser can run this in an offline worker.
    function raster({points,n,method}) {
        const xs=points.map(p=>p.x), ys=points.map(p=>p.y);
        const x0=Math.min(...xs), y0=Math.min(...ys);
        const dx=(Math.max(...xs)-x0)/(n-1), dy=(Math.max(...ys)-y0)/(n-1);
        if(!dx || !dy || points.length<3)return null;
        const field=new Float64Array(n*n).fill(NaN);
        const output={x0,y0,dx,dy,n,field};
        if(['nearest','cubic','rbf'].includes(method)) {
            // Same local 12-neighbour IDW powers as the photo overlay.
            const count=method==='nearest'?1:12, power=method==='rbf'?1.5:1;
            function tree(items,axis) {
                if(!items.length)return null;
                items.sort((a,b)=>a[axis]-b[axis]);
                const mid=items.length>>1, next=axis==='x'?'y':'x';
                return {p:items[mid],axis,left:tree(items.slice(0,mid),next),right:tree(items.slice(mid+1),next)};
            }
            const stride=Math.max(1,Math.floor(points.length/4000));
            const root=tree(points.filter((_,i)=>i%stride===0),'x'), dist=new Float64Array(count), values=new Float64Array(count);
            function visit(node,x,y) {
                if(!node)return;
                const p=node.p, ax=x-p.x, ay=y-p.y, d=ax*ax+ay*ay;
                const delta=node.axis==='x'?ax:ay;
                let k=count-1;
                if(d<dist[k]){
                    while(k && dist[k-1]>d){
                        dist[k]=dist[k-1];values[k]=values[k-1];--k;
                    }
                    dist[k]=d;values[k]=p.v;
                }
                visit(delta<0?node.left:node.right,x,y);
                if(delta*delta<dist[count-1])visit(delta<0?node.right:node.left,x,y);
            }
            for(let j=0;j<n;j++)for(let i=0;i<n;i++){
                dist.fill(Infinity);
                visit(root,x0+i*dx,y0+j*dy);
                let sum=0,weight=0;
                if(count===1 || dist[0]<1e-20)field[j*n+i]=values[0];
                else {
                    for(let k=0;k<count && isFinite(dist[k]);k++){
                        const w=1/Math.pow(dist[k],power);
                        sum+=values[k]*w;weight+=w;
                    }
                    field[j*n+i]=sum/weight;
                }
            }
            return output;
        }

        // Bowyer-Watson with a sorted sweep. Once the right edge of a
        // circumcircle is behind the sweep the triangle is final.
        const span=Math.max(dx,dy)*(n-1)*32;
        const pts=points.sort((a,b)=>a.x-b.x||a.y-b.y)
            .filter((p,i,a)=>!i||p.x!==a[i-1].x||p.y!==a[i-1].y);
        const end=pts.length;
        pts.push({x:x0-span,y:y0-span},{x:x0+span,y:y0-span},{x:x0,y:y0+span});
        let active=[], filled=false;
        function triangle(i,j,k){
            const a=pts[i], b=pts[j], c=pts[k];
            const bx=b.x-a.x, by=b.y-a.y, cx=c.x-a.x, cy=c.y-a.y;
            const det=bx*cy-by*cx;
            if(Math.abs(det)<1e-15)return;
            const u=(bx*bx+by*by)/2, v=(cx*cx+cy*cy)/2;
            const rx=(cy*u-by*v)/det, ry=(bx*v-cx*u)/det;
            active.push({i,j,k,x:a.x+rx,y:a.y+ry,r2:rx*rx+ry*ry,det});
        }
        function draw({i,j,k,det}){
            if(i>=end||j>=end||k>=end)return;
            const a=pts[i],b=pts[j],c=pts[k];
            const left=Math.max(0,Math.floor((Math.min(a.x,b.x,c.x)-x0)/dx));
            const right=Math.min(n-1,Math.ceil((Math.max(a.x,b.x,c.x)-x0)/dx));
            const bottom=Math.max(0,Math.floor((Math.min(a.y,b.y,c.y)-y0)/dy));
            const top=Math.min(n-1,Math.ceil((Math.max(a.y,b.y,c.y)-y0)/dy));
            for(let y=bottom;y<=top;y++)for(let x=left;x<=right;x++){
                const u=x0+dx*x-a.x,v=y0+dy*y-a.y;
                const wb=(u*(c.y-a.y)-v*(c.x-a.x))/det;
                const wc=(v*(b.x-a.x)-u*(b.y-a.y))/det;
                if(wb>=-1e-9 && wc>=-1e-9 && wb+wc<=1+1e-9){
                    field[y*n+x]=a.v+wb*(b.v-a.v)+wc*(c.v-a.v);
                    filled=true;
                }
            }
        }
        triangle(end,end+1,end+2);
        const edges=new Map();
        function edge(i,j) {
            const key=Math.min(i,j)*(end+3)+Math.max(i,j);
            if(!edges.delete(key))edges.set(key,[i,j]);
        }
        for(let k=0;k<end;k++) {
            const p=pts[k];
            let keep=0;
            edges.clear();
            for(const t of active) {
                const u=p.x-t.x,v=p.y-t.y;
                if(u>0 && u*u>t.r2+1e-10)draw(t);
                else if(u*u+v*v<=t.r2+1e-10){
                    edge(t.i,t.j);edge(t.j,t.k);edge(t.k,t.i);
                }else active[keep++]=t;
            }
            active.length=keep;
            for(const [a,b] of edges.values())triangle(a,b,k);
        }
        for(const t of active)draw(t);
        return filled?output:null;
    }

    const scalarChannels={d:'D',a:'S₁',b:'S₂'};
    const vectorChannels={d:'|B₁|−|B₂|',a:'|B₁|',b:'|B₂|',
        ax:'X₁',ay:'Y₁',az:'Z₁',bx:'X₂',by:'Y₂',bz:'Z₂',dx:'X₁−X₂',dy:'Y₁−Y₂',dz:'Z₁−Z₂'};
    function create(THREE, parent, project, ground, simulated = false, hasProbeMounts = () => true) {
        const root = new THREE.Group(), heat = new THREE.Group();
        root.name = simulated ? 'DemoSurvey' : 'ReceiverSurvey';
        root.add(heat);
        parent.add(root);
        const tiles = new Map();
        const history = [];
        const measured=[];
        let hasArea=false, grid=null, dirty=false, worker=null, computing=false, revision=0;
        let useWorker=typeof Worker!=='undefined';
        let channels=scalarChannels;

        let first = null, latest = null, previousSeq = -1;
        const options={ reading:true,channel:'d', zero:true, palette:'MagLab', reverse:false, opacity:.84,
            levels:30, gridSize:200, interpolation:'tri', scale:'auto', window:30, offset:1.6, gain:1, interval:5, radius:6, fill:true,
            map:true, profile:true, curtain:true, contours:false, surface:true };
        let range=0, profileDirty=false, scaleDirty=false, table=charts.lut(options.palette,false);
        let origins={}, low=0, pinned=null, from=0;
        function band(f) {
            return 3*Math.max(0,Math.min(options.levels-1,Math.floor((.5+.5*f)*options.levels)));
        }
        function paint(dst,i,f) {
            const k=band(f);
            dst[i]=table[k]; dst[i+1]=table[k+1]; dst[i+2]=table[k+2];
        }
        let lastDraw = -Infinity, lastProfile = -Infinity;
        // Only subdivide the newest samples. Reserve GPU storage once even for the full history view.
        const smoothTail=2048, profileCapacity=historyLimit+smoothTail*2;
        const stats = { received: 0, mapped: 0, rejected: 0, skipped: 0, reordered:0, repeated:0, clockJumps:0 };

        // The profile is a pair of persistent draw calls, even after long runs.
        function drawable(vertices, line) {
            const g = new THREE.BufferGeometry();
            g.setAttribute('position', new THREE.BufferAttribute(new Float32Array(vertices * 3), 3)
                .setUsage(THREE.DynamicDrawUsage));
            g.setAttribute('color', new THREE.BufferAttribute(new Uint8Array(vertices * 3), 3, true)
                .setUsage(THREE.DynamicDrawUsage));
            g.setDrawRange(0, 0);
            const item = line
                ? new THREE.LineSegments(g, new THREE.LineBasicMaterial({ vertexColors: true, transparent:true, opacity:.98, depthWrite:false }))
                : new THREE.Mesh(g, new THREE.MeshBasicMaterial({
                    vertexColors: true, transparent: true, opacity: 0.36, depthWrite: false, side: THREE.DoubleSide
                }));
            item.frustumCulled = false;
            item.renderOrder = line ? 8 : 7;
            root.add(item);
            return item;
        }
        const trace = drawable(profileCapacity * 2, true);
        const curtain = drawable(profileCapacity * 6, false);
        const baseLine = drawable(profileCapacity * 2, true);
        const surface = drawable(profileCapacity * 2, true);
        baseLine.material.dispose();
        baseLine.material = new THREE.LineDashedMaterial({color:0xeafaff,dashSize:.34,gapSize:.21,
            transparent:true,opacity:.60,depthWrite:false});
        baseLine.geometry.setAttribute('lineDistance',new THREE.BufferAttribute(new Float32Array(profileCapacity*2),1));
        const iso=new THREE.Group();
        root.add(iso);
        iso.visible=false;

        function removeTile(key) {
            const tile = tiles.get(key);
            tiles.delete(key);
            disposeTile(tile);
        }
        function disposeTile(tile) {
            heat.remove(tile.mesh);
            tile.lines.removeFromParent();
            tile.lines.geometry.dispose();
            tile.lines.material.dispose();
            tile.mesh.geometry.dispose();
            tile.mesh.material.map.dispose();
            tile.mesh.material.dispose();
        }

        function tileAt(tx, ty) {
            const key = tx + ',' + ty;
            let tile = tiles.get(key);
            if (tile) {
                tiles.delete(key);
                tiles.set(key, tile);
                return tile;
            }
            if (tiles.size >= tileLimit) removeTile(tiles.keys().next().value);
            tile=makeTile(side,tx*side,ty*side);
            const size=side*side;
            Object.assign(tile,{support:new Uint8Array(size),firstCell:new Uint16Array(size),
                sum:new Float64Array(size),weight:new Float32Array(size)});
            tiles.set(key,tile);
            return tile;
        }
        function makeTile(n,x,y) {
            const pixels=new Uint8Array(4*n*n);
            const map=new THREE.DataTexture(pixels,n,n);
            map.magFilter=map.minFilter=THREE.NearestFilter;
            const geometry=new THREE.PlaneGeometry(1,1);
            const mesh = new THREE.Mesh(geometry, new THREE.MeshBasicMaterial({
                map, transparent: true, depthWrite: false, polygonOffset: true, polygonOffsetFactor: -2
            }));
            mesh.position.set(x+side/2,y+side/2,(ground(x,y)||0)+.08);
            mesh.scale.set(side,side,1);
            // Blend over the non-depth-writing water (order 5) at mean sea level.
            mesh.renderOrder = 6;
            heat.add(mesh);
            const lines=new THREE.LineSegments(new THREE.BufferGeometry(), new THREE.LineBasicMaterial({
                transparent:true,opacity:.86,vertexColors:true,depthWrite:false
            }));
            lines.frustumCulled=false;
            lines.renderOrder=7;
            lines.geometry.setDrawRange(0,0);
            iso.add(lines);
            mesh.material.opacity=options.opacity;
            return {mesh,lines,x,y,n,pixels,dirty:true,isoDirty:true};
        }

        function invalidateGrid() {
            ++revision;
            hasArea=false;
            if(grid)disposeTile(grid);
            grid=null;
            dirty=false;
        }
        function acceptGrid(result) {
            if(!result){
                invalidateGrid();
                return;
            }
            const {x0,y0,dx,dy,n}=result;
            grid??=makeTile(n,x0,y0);
            Object.assign(grid,result,{x:x0,y:y0,dirty:true,isoDirty:true});
            grid.mesh.position.set(x0+dx*(n-1)/2,y0+dy*(n-1)/2,ground(x0,y0)+.08);
            grid.mesh.scale.set(dx*(n-1),dy*(n-1),1);
            // Sample centres include both measured endpoints.
            const texture=grid.mesh.material.map;
            texture.offset.set(.5/n,.5/n);
            texture.repeat.set(1-1/n,1-1/n);
            grid.lines.scale.set(dx,dy,1);
            grid.lines.position.set(x0,y0,0);
        }
        function updateGrid() {
            if(!dirty || computing || !options.fill || measured.length<3)return;
            dirty=false;
            // Skip worker allocations while a vehicle is parked or on the first axis-aligned leg.
            if(!hasArea){
                const a=measured[0];
                hasArea=measured.some(p=>p.y!==a.y) && measured.some(p=>p.x!==a.x);
                if(!hasArea)return;
            }
            const task={points:measured.map(p=>({x:p.x,y:p.y,v:p[options.channel]})),
                method:options.interpolation,n:options.gridSize};
            if(useWorker){
                try {
                    if(!worker){
                        const code=raster.toString()+';onmessage=e=>{const r=raster(e.data);postMessage(r,r?[r.field.buffer]:[])}';
                        const url=URL.createObjectURL(new Blob([code],{type:'text/javascript'}));
                        try { worker=new Worker(url); } finally { URL.revokeObjectURL(url); }
                        worker.onerror=()=>{
                            worker.terminate();
                            worker=null;
                            computing=useWorker=false;
                            dirty=true;
                            lastDraw=-Infinity;
                        };
                    }
                    const epoch=revision;
                    worker.onmessage=e=>{
                        computing=false;
                        if(epoch===revision)acceptGrid(e.data);
                        lastDraw=-Infinity;
                    };
                    computing=true;
                    worker.postMessage(task);
                    return;
                } catch (_) {
                    computing=useWorker=false;
                }
            }
            acceptGrid(raster(task));
        }
        function renderGrid() {
            const {n,field,dx,dy,x,y}=grid;
            if(grid.dirty){
                for(let i=0;i<field.length;++i){
                    const valid=Number.isFinite(field[i]);
                    if(valid)paint(grid.pixels,i*4,(field[i]-baseline()-low)/(range||1));
                    grid.pixels[4*i+3]=valid?255:0;
                }
                grid.mesh.material.map.needsUpdate=true;
                grid.chartDirty=true;
                grid.dirty=false;
            }
            if(iso.visible && grid.isoDirty) {
                charts.contours(THREE,options.interval,-.5,-.5,n,
                    (i,j)=>i<n && j<n?field[j*n+i]-baseline():NaN,
                    (i,j)=>ground(x+dx*i,y+dy*j),grid.lines);
                grid.isoDirty=false;
            }
        }

        function markDirty(tile,tx,ty,x,y) {
            tile.dirty=tile.isoDirty=true;
            if(x===tile.x || y===tile.y){
                for(const key of [(tx-1)+','+ty,tx+','+(ty-1),(tx-1)+','+(ty-1)]){
                    const other=tiles.get(key);
                    if(other)other.isoDirty=true;
                }
            }
        }
        function gridValue(tile,i){
            return tile.support[i]?tile.sum[i]/tile.weight[i]:NaN;
        }
        function deposit(p) {
            // Compact-support inverse-distance weighting. Empty pixels remain transparent.
            let tile, tx, ty;
            const radius=options.radius;
            for (let y = Math.floor(p.y - radius); y <= p.y + radius; ++y) {
                for (let x = Math.floor(p.x - radius); x <= p.x + radius; ++x) {
                    const d2 = (x + 0.5 - p.x) ** 2 + (y + 0.5 - p.y) ** 2;
                    if (d2 >= radius * radius || !Number.isFinite(ground(x + 0.5, y + 0.5))) continue;
                    const ix = Math.floor(x / side), iy = Math.floor(y / side);
                    if (ix !== tx || iy !== ty) {
                        tx = ix; ty = iy;
                        tile = tileAt(tx, ty);
                    }
                    const i = (y - ty * side) * side + x - tx * side;
                    const w = (1 - d2 / (radius * radius)) / (0.25 + d2);
                    // A repeated stationary fix still supports one cell only. Expand the
                    // footprint once two distinct measurement cells overlap this pixel.
                    const cell=1+(Math.floor(p.y)-y+16)*32+(Math.floor(p.x)-x+16);
                    if (!tile.firstCell[i])tile.firstCell[i]=cell;
                    const measured=Math.floor(p.x)===x && Math.floor(p.y)===y;
                    if(measured && tile.support[i]!==2){
                        tile.support[i]=2;
                        tile.sum[i]=tile.weight[i]=0;
                    }
                    if(!measured && tile.support[i]===2)continue;
                    if(!measured && tile.firstCell[i]!==cell)tile.support[i]=1;
                    tile.weight[i] += w;
                    tile.sum[i] += w * p[options.channel];
                    markDirty(tile,tx,ty,x,y);
                }
            }
        }

        function baseline() { return options.zero ? pinned ?? origins[options.channel] ?? 0 : 0; }
        function value(p) { return p[options.channel]-baseline(); }
        function rescale(force=true) {
            scaleDirty=false;
            const oldLow=low,oldRange=range;
            const samples=measured.length?measured:history;
            if(options.scale!=='fixed' || !range){
                let min=Infinity,max=-Infinity;
                if(options.scale==='p95'){
                    const sorted=samples.map(value).sort((a,b)=>a-b);
                    const cut=Math.floor(sorted.length*.025);
                    min=sorted[cut];max=sorted[sorted.length-1-cut];
                }else for(const p of samples){
                    const v=value(p);
                    if(v<min)min=v;
                    if(v>max)max=v;
                }
                low=samples.length?(min+max)/2:0;
                range=samples.length?(max-min)/2:0;
            }
            if(!force && oldLow===low && oldRange===range)return;
            for (const tile of tiles.values()) tile.dirty=tile.isoDirty=true;
            if(grid)grid.dirty=grid.isoDirty=true;
            profileDirty=true;
        }
        function locate(p) {
            const point=project(p.lon,p.lat,p.alt);
            // Keep the aligned vehicle and standalone sensor in the same AMSL frame.
            if(point && Number.isFinite(p.vehiclePosition?.z))point.z=p.vehiclePosition.z;
            if(point && [point.x,point.y,point.z].every(Number.isFinite)) {
                p.x=point.x; p.y=point.y; p.z=point.z;
                // No surveyed sensor offsets are available for the Q3000.
                if(!hasProbeMounts()) {
                    p.probes=null;
                    return;
                }
                if([p.pitch,p.roll,p.yaw].every(Number.isFinite)) {
                    const rad=Math.PI/180;
                    const rotation=new THREE.Quaternion().setFromEuler(new THREE.Euler(p.pitch*rad,p.roll*rad,-p.yaw*rad,'ZXY'));
                    const pos=new THREE.Vector3(p.x,p.y,p.z);
                    p.probes=global.MagTwinModels.probes(THREE,pos,rotation,simulated?p.wingMounts:null);
                    // D is attached to the midpoint, B1 and B2 to individual housings.
                    const mid=['a','ax','ay','az','aResidual'].includes(options.channel)?p.probes[0]:options.channel[0]==='b'?p.probes[1]:
                        p.probes[0].clone().lerp(p.probes[1],.5);
                    p.x=mid.x; p.y=mid.y; p.z=mid.z;
                }
            }
        }
        function reproject(){
            for(const p of new Set([...history,...measured]))if(p.x!==undefined)locate(p);
            remap();
            profileDirty=true;
        }
        function remap() {
            for(const key of tiles.keys())removeTile(key);
            invalidateGrid();
            for(const p of measured)deposit(p);
            dirty=true;
        }
        function map(p) {
            measured.push(p);
            if(measured.length>historyLimit){
                measured.splice(0,1024);
                remap();
            } else deposit(p);
            dirty=true;
            p.mapped=true;
        }
        function configure(changes) {
            // A paused replay still needs a new raster when the channel or interpolation changes.
            lastDraw=-Infinity;
            if(changes.channel && !Object.hasOwn(channels,changes.channel))changes={...changes,channel:'d'};
            const next=changes.channel && changes.channel!==options.channel;
            const regrid=['radius','fill','gridSize','interpolation'].some(k=>changes[k]!==undefined && options[k]!==changes[k]);
            if(next)pinned=null;
            if(next || changes.zero!==undefined && changes.zero!==options.zero)range=0;
            Object.assign(options,changes);
            table=charts.lut(options.palette,options.reverse,options.levels);
            if(grid)grid.mesh.material.opacity=options.opacity;
            heat.visible=options.map;
            iso.visible=options.contours;
            trace.visible=options.profile;
            baseLine.visible=options.profile||options.curtain;
            curtain.visible=options.curtain;
            surface.visible=options.surface;
            if (next) reproject();
            else if (regrid) remap();
            for (const tile of tiles.values()) tile.mesh.material.opacity=options.opacity;
            rescale();
        }
        function selectSystem(vector,frame) {
            channels=vector?vectorChannels:scalarChannels;
            if(simulated && Number.isFinite(frame?.aResidual) && Number.isFinite(frame?.bResidual))
                channels={...channels,aResidual:'T₁−IGRF',bResidual:'T₂−IGRF'};
            if(Number.isFinite(frame?.amc))channels={...channels,amc:'AMC'};
            if(Number.isFinite(frame?.itl))channels={...channels,itl:'ITL-ACNN'};
            if(!Object.hasOwn(channels,options.channel))options.channel='d';
        }
        // Take ownership of the last completed raster only. No worker, probe history
        // or mutable GPU resources are shared with the next recording.
        function snapshot() {
            if(!measured.length)return null;
            lastDraw=-Infinity;
            tick(latest.ms);
            const layer=new THREE.Group();
            layer.name='PriorSurvey';
            for(const tile of grid?[grid]:tiles.values()) {
                const mesh=tile.mesh.clone();
                mesh.geometry=tile.mesh.geometry.clone();
                mesh.material=tile.mesh.material.clone();
                const source=tile.mesh.material.map;
                const texture=new THREE.DataTexture(tile.pixels.slice(),tile.n,tile.n);
                texture.offset.copy(source.offset);
                texture.repeat.copy(source.repeat);
                texture.needsUpdate=true;
                mesh.material.map=texture;
                mesh.material.opacity=.4;
                mesh.position.z-=.035;
                mesh.renderOrder=5.5;
                layer.add(mesh);
            }
            return layer.children.length ? layer : null;
        }
        function reset(vector) {
            if(typeof vector==='boolean')selectSystem(vector);
            for (const key of tiles.keys()) removeTile(key);
            invalidateGrid();
            measured.length=0;
            history.length=0;
            first=latest=pinned=null;
            range=low=0;
            origins={};
            previousSeq=-1;
            lastProfile=-Infinity;
            from=0;
            lastDraw=-Infinity;
            for(const key in stats) stats[key]=0;
            for(const item of [trace,curtain,baseLine,surface]) item.geometry.setDrawRange(0,0);
            rescale();
        }
        function append(batch) {
            for (const sample of batch) {
                if(latest && (sample.vector!==latest.vector || sample.session!==latest.session ||
                              (sample.source!==latest.source && sample.recorded===undefined)))reset();
                if (!Number.isSafeInteger(sample.seq) || sample.seq<=previousSeq ||
                    ![sample.ms,sample.a,sample.b,sample.a-sample.b].every(Number.isFinite) ||
                    Math.max(Math.abs(sample.a),Math.abs(sample.b))>1e12) {
                    ++stats.rejected;
                    continue;
                }
                if(latest && sample.ms<latest.ms) { ++stats.reordered; continue; }
                const d=sample.a-sample.b;
                const p={...sample,d,gap:!latest || sample.seq!==previousSeq+1 || sample.ms-latest.ms>gapMs};
                if(sample.vector){
                    if(!Array.isArray(sample.axes) || sample.axes.length!==6 ||
                       !sample.axes.every(n=>Number.isFinite(n)&&Math.abs(n)<=1e12)){
                        ++stats.rejected;
                        continue;
                    }
                    [p.ax,p.ay,p.az,p.bx,p.by,p.bz]=sample.axes;
                    p.dx=p.ax-p.bx; p.dy=p.ay-p.by; p.dz=p.az-p.bz;
                }
                if (latest && Number.isFinite(p.sensorTime) && Number.isFinite(latest.sensorTime)) {
                    if (p.source!=='REPLAY' && p.sensorTime<latest.sensorTime) { ++stats.clockJumps; p.gap=true; p.clockJump=true; }
                    if (p.sensorTime===latest.sensorTime) ++stats.repeated;
                }
                if(first===null) {
                    first=d;
                    selectSystem(p.vector,p);
                    origins=Object.fromEntries(Object.keys(channels).map(key=>[key,p[key]]));
                    rescale();
                }
                if(latest && sample.seq>previousSeq+1) stats.skipped+=sample.seq-previousSeq-1;
                previousSeq=p.seq;
                ++stats.received;
                // Geotag from the same probe frame, never the last known vehicle position.
                if(!p.clockJump && p.fix>=3 && [p.lon,p.lat,p.alt].every(Number.isFinite)
                   && (simulated || (Math.abs(p.lon)<=180 && Math.abs(p.lat)<=90 && (p.lon!==0||p.lat!==0)))) {
                    locate(p);
                    if(p.recorded!==false && p.x!==undefined && Number.isFinite(ground(p.x,p.y))) {
                        map(p);
                        ++stats.mapped;
                    }
                }
                p.d0=origins.d;
                p.delta=d-p.d0;
                latest=p;
                history.push(p);
                if(!measured.length || p.recorded!==false)scaleDirty=true;
                profileDirty=true;
            }
            if(history.length>historyLimit) {
                const n=history.length-historyLimit;
                history.splice(0,n);
                from=Math.max(0,from-n);
            }
        }

        // Keep anomaly detection and the curtain anchored to the probe baseline.
        // Changing the colour range must not move the anomaly threshold.
        function reference(){return options.zero?0:origins[options.channel]??0;}
        function deviation(p){return value(p)-reference();}
        function height(p) {
            return p.z+options.offset+Math.max(-1,Math.min(1,deviation(p)/(Math.abs(low-reference())+range||1)))*options.gain*3.5;
        }
        function rebuildProfile() {
            let lines=0,faces=0,distance=0;
            function vertex(item,i,p,top) {
                const attrs=item.geometry.attributes;
                attrs.position.setXYZ(i,p.x,p.y,item===surface ? .11 : top ? height(p) : p.z+options.offset);
                paint(attrs.color.array,i*3,(value(p)-low)/(range||1));
                if (!top && item===curtain) {
                    for(let j=0;j<3;++j) attrs.color.array[i*3+j]*=.45;
                }
            }
            function segment(a,b) {
                const length=Math.hypot(b.x-a.x,b.y-a.y,b.z-a.z);
                for (const p of [a,b]) {
                    vertex(trace,lines,p,true);
                    vertex(surface,lines,p,true);
                    vertex(baseLine,lines,p,false);
                    if(p===b) distance+=length;
                    baseLine.geometry.attributes.lineDistance.setX(lines++,distance);
                }
                const va=deviation(a), vb=deviation(b);
                if(va*vb<0) {
                    const t=va/(va-vb);
                    const cross={x:a.x+(b.x-a.x)*t,y:a.y+(b.y-a.y)*t,z:a.z+(b.z-a.z)*t,
                        [options.channel]:baseline()+reference()};
                    for(const end of [a,b]) {
                        vertex(curtain,faces++,end,false);
                        vertex(curtain,faces++,cross,false);
                        vertex(curtain,faces++,end,true);
                    }
                    return;
                }
                vertex(curtain,faces++,a,false);
                vertex(curtain,faces++,b,false);
                vertex(curtain,faces++,a,true);
                vertex(curtain,faces++,a,true);
                vertex(curtain,faces++,b,false);
                vertex(curtain,faces++,b,true);
            }
            // Monotone cubic Hermite interpolation. Pass through every measured
            // knot and do not invent extrema, bridge gaps or change the recorded values.
            const key=options.channel;
            function valid(a,b) {
                if(!a||!b||b.gap||a.x===undefined||b.x===undefined)return false;
                const length=Math.hypot(b.x-a.x,b.y-a.y,b.z-a.z);
                return length>=.005 && length<=50;
            }
            function slope(a,b) { return a*b<=0 ? 0 : 2*a*b/(a+b); }
            for(let i=from+1;i<history.length;++i) {
                const a=history[i-1],b=history[i];
                if(!valid(a,b))continue;
                const prev=history[i-2],next=history[i+1];
                const left=i>from+1 && valid(prev,a), right=valid(b,next);
                if(i<history.length-smoothTail || (!left&&!right)) {
                    segment(a,b);
                    continue;
                }
                const delta=b[key]-a[key];
                const m0=left?slope(a[key]-prev[key],delta):delta;
                const m1=right?slope(delta,next[key]-b[key]):delta;
                let last=a;
                for(let step=1;step<3;++step){
                    const t=step/3,u=1-t;
                    const p={x:a.x*u+b.x*t,y:a.y*u+b.y*t,z:a.z*u+b.z*t,
                        [key]:a[key]+delta*t*t*(3-2*t)+t*u*(u*m0-t*m1)};
                    segment(last,p);
                    last=p;
                }
                segment(last,b);
            }
            for(const item of [trace,curtain,baseLine,surface]) {
                const count=item===curtain?faces:lines;
                item.geometry.setDrawRange(0,count);
                for(const attr of Object.values(item.geometry.attributes)) {
                    if(!count) continue;
                    attr.updateRange.offset=0;
                    attr.updateRange.count=count*attr.itemSize;
                    attr.needsUpdate=true;
                }
            }
            profileDirty=false;
        }
        function tick(ms,force=false) {
            const drawMap=force || ms<lastDraw || ms-lastDraw>=200;
            if(!drawMap && ms>=lastProfile && ms-lastProfile<30)return false;
            lastProfile=ms;
            const start=from;
            from=0;
            if (options.window===-1) {
                from=history.length-1;
                while(from>0 && !history[from].gap) --from;
                from=Math.max(0,from);
            } else if(options.window>0) {
                from=Math.min(start,history.length);
                while(from>0 && history[from-1].ms>=ms-options.window*1000) --from;
                while(from<history.length && history[from].ms<ms-options.window*1000) ++from;
            }
            if(from!==start) profileDirty=true;
            if(scaleDirty && (drawMap || !range) && (options.scale!=='fixed'||!range)) rescale(false);
            if(profileDirty) rebuildProfile();
            if(!drawMap)return true;
            lastDraw=ms;
            if(!heat.visible && !iso.visible)return true;
            updateGrid();
            if(grid)renderGrid();
            for(const tile of tiles.values()) {
                tile.mesh.visible=tile.lines.visible=!grid;
                if(grid)continue;
                if(tile.dirty) {
                    for(let i=0;i<tile.weight.length;++i) {
                        if(!tile.support[i])continue;
                        const v=gridValue(tile,i);
                        paint(tile.pixels,i*4,(v-baseline()-low)/(range||1));
                        tile.pixels[i*4+3]=tile.support[i]===2?245:Math.min(205,Math.round(tile.weight[i]*1800));
                    }
                    tile.mesh.material.map.needsUpdate=true;
                    tile.chartDirty=true;
                    tile.dirty=false;
                }
                if (iso.visible && tile.isoDirty) {
                    const field=(x,y)=>{
                        const near=(x<side && y<side)?tile:tiles.get(Math.floor((tile.x+x)/side)+','+Math.floor((tile.y+y)/side));
                        if (!near) return NaN;
                        const i=(y%side)*side+x%side;
                        return near.weight[i]>.025?gridValue(near,i)-baseline():NaN;
                    };
                    charts.contours(THREE,options.interval,tile.x,tile.y,side,field,ground,tile.lines);
                    tile.isoDirty=false;
                }
            }
            return true;
        }
        return {
            root,surface,reproject,history,stats,append,reset,snapshot,tick,baseline,remap,configure,options,value,height,deviation,
            get latest(){return latest;}, get range(){return range;}, get mid(){return low;},
            get start(){return from;}, get tileCount(){return tiles.size;},
            get channels(){return channels;},
            get label(){
                const name=channels[options.channel];
                return options.zero?'Δ'+(name.includes('−')?'('+name+')':name):name;
            },
            // The inset and WebGL share one raster. Canvas rows run opposite to ENU north.
            drawGrid(ctx,center,scale,w,h){
                ctx.save();
                ctx.translate(w/2,h/2);
                ctx.scale(scale,-scale);
                ctx.globalAlpha=options.opacity;
                for(const tile of grid?[grid]:tiles.values()){
                    const x=tile.x-center.x,y=tile.y-center.y,n=tile.n;
                    const width=grid?grid.dx*(n-1):side,height=grid?grid.dy*(n-1):side;
                    if(x>w/(2*scale)||x+width< -w/(2*scale)||y>h/(2*scale)||y+height< -h/(2*scale))continue;
                    if(!tile.chart){
                        tile.chart=document.createElement('canvas');
                        tile.chart.width=tile.chart.height=n;
                    }
                    if(tile.chartDirty){
                        const image=new ImageData(new Uint8ClampedArray(tile.pixels.buffer),n,n);
                        tile.chart.getContext('2d').putImageData(image,0,0);
                        tile.chartDirty=false;
                    }
                    ctx.imageSmoothingEnabled=false;
                    ctx.drawImage(tile.chart,x,y,width,height);
                }
                ctx.restore();
            },
            gridAt(x,y){
                if(grid){
                    const {n,dx,dy,field}=grid;
                    const u=(x-grid.x)/dx, v=(y-grid.y)/dy;
                    if(u<0||u>n-1||v<0||v>n-1)return NaN;
                    const i=Math.min(n-2,Math.floor(u)),j=Math.min(n-2,Math.floor(v));
                    const a=j*n+i, fx=u-i, fy=v-j;
                    return (field[a]*(1-fx)+field[a+1]*fx)*(1-fy)+
                           (field[a+n]*(1-fx)+field[a+n+1]*fx)*fy-baseline();
                }
                const tile=tiles.get(Math.floor(x/side)+','+Math.floor(y/side));
                return tile?gridValue(tile,(Math.floor(y)-tile.y)*side+Math.floor(x)-tile.x)-baseline():NaN;
            },
            pin(){if(latest) {pinned=latest[options.channel];configure({zero:true});}},
            color(p) {
                const i=band((value(p)-low)/(range||1));
                return 'rgb('+table[i]+','+table[i+1]+','+table[i+2]+')';
            },
            dispose(){
                worker?.terminate();
                reset();
                for(const item of [trace,curtain,baseLine,surface]){
                    item.geometry.dispose();
                    item.material.dispose();
                }
                root.removeFromParent();
            }
        };
    }
    global.MagTwinSurvey=Object.freeze({create,windowMs:30000,gapMs});
})(window);
