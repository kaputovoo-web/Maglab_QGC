// Visual launch site in ENU metres. No change to the autopilot's Home or altitude Facts.
(function(global) {
    'use strict';
    const radius=3.2, bevel=.84;
    const corners=[[-1,-1],[1,-1],[1,1],[-1,1]];
    const outline=[[-radius+bevel,-radius],[radius-bevel,-radius],[radius,-radius+bevel],
        [radius,radius-bevel],[radius-bevel,radius],[-radius+bevel,radius],[-radius,radius-bevel],[-radius,-radius+bevel]];

    // A single local texture holds the non-slip deck, landing markings and original HYH artwork.
    function deckPaint(T) {
        const canvas=document.createElement('canvas');
        canvas.width=canvas.height=1024;
        const c=canvas.getContext('2d');
        const panels=[-382,382];
        c.translate(512,512);
        c.fillStyle='#152c3b';
        c.fillRect(-512,-512,1024,1024);
        c.strokeStyle='#284250';
        c.lineWidth=2;
        c.beginPath();
        for(let i=-448;i<=448;i+=128){
            c.moveTo(-512,i);c.lineTo(512,i);c.moveTo(i,-512);c.lineTo(i,512);
        }
        c.stroke();
        function rim(size,width,color) {
            c.beginPath();
            for(const [x,y] of outline)c.lineTo(x*size,y*size);
            c.closePath();c.lineWidth=width;c.strokeStyle=color;c.stroke();
        }
        rim(155,6,'#77dadd');
        rim(149,2,'#6d8895');
        function arc(r,start,end,width,color) {
            c.beginPath();c.arc(0,0,r,start,end);c.lineWidth=width;c.strokeStyle=color;c.stroke();
        }
        c.fillStyle='#1e3949';
        c.beginPath();c.arc(0,0,284,0,2*Math.PI);c.fill();
        arc(280,0,Math.PI*2,3,'#75d9df');
        arc(206,0,Math.PI*2,3,'#75d9df');
        for(let i=0;i<4;i++){
            c.rotate(Math.PI/2);
            arc(248,.09,Math.PI/2-.09,18,'#effafa');
            c.fillStyle='#ffb54e';
            c.beginPath();c.moveTo(0,-255);c.lineTo(-17,-288);c.lineTo(17,-288);c.fill();
            for(let j=0;j<5;j++){
                c.save();c.translate(366+j*23,458-j*23);c.rotate(-Math.PI/4);
                c.fillRect(-11,-14,15,28);c.restore();
            }
            c.fillStyle='#64e6de';
            for(const x of [-262,152])c.fillRect(x,-461,110,7);
        }
        c.fillStyle='#f5fbfb';
        c.fillRect(-104,-133,51,266);c.fillRect(53,-133,51,266);c.fillRect(-60,-23,120,46);
        for(const x of panels){
            c.beginPath();c.roundRect(x-84,-88,168,176,19);c.fill();
        }
        const texture=new T.CanvasTexture(canvas);
        texture.anisotropy=4;
        const logo=new Image();
        logo.onload=()=>{
            for(const x of panels)c.drawImage(logo,x-79,-64,158,128);
            texture.needsUpdate=true;
        };
        texture.addEventListener('dispose',()=>{logo.onload=null;});
        logo.src='HYH.webp';
        return texture;
    }

    function build(T,root) {
        const shape=new T.Shape(outline.map(([x,y])=>new T.Vector2(x,y)));
        const top=new T.ShapeGeometry(shape);
        const {position,uv}=top.attributes;
        for(let i=0;i<position.count;i++)
            uv.setXY(i,.5+position.getX(i)/(radius*2),.5+position.getY(i)/(radius*2));
        const surface=new T.Mesh(top,new T.MeshBasicMaterial({map:deckPaint(T)}));
        surface.name='HYH_Deck';
        root.add(surface);
        const rim=new T.ExtrudeGeometry(shape,{depth:1,bevelEnabled:false});
        const graphite=new T.MeshPhongMaterial({color:0x203747,shininess:32});
        const alloy=new T.MeshPhongMaterial({color:0x627a89,shininess:55});
        const light=new T.MeshBasicMaterial({color:0x42e0dd});
        function band(low,high,scale,material){
            const layer=new T.Mesh(rim,material);
            layer.position.z=low;
            layer.scale.set(scale,scale,high-low);
            root.add(layer);
        }
        band(-.075,-.003,1,alloy);
        band(-.11,-.075,.993,light);
        band(-.33,-.11,.99,graphite);
        band(-.385,-.33,.95,alloy);
        const legs=new T.Group();
        legs.position.z=-.385;
        const column=new T.CylinderGeometry(.2,.24,1,12);
        column.rotateX(Math.PI/2);
        for(const [x,y] of corners){
            const pile=new T.Mesh(column,graphite);
            pile.position.set(x*2.36,y*2.36,-.5);
            legs.add(pile);
        }
        root.add(legs);
        return legs;
    }

    function create(T,world) {
        const root=new T.Group(), up=new T.Vector3(), inverse=new T.Quaternion();
        root.name='HYH_LaunchPad';
        root.visible=false;
        world.add(root);
        let legs=null,site=null,home=null,parked=false,base=null;
        function reset(){
            root.visible=false;
            site=home=base=null;
            parked=false;
        }
        function observe(sample,p,project) {
            const [lon,lat,alt]=sample.home||[];
            const rel=sample.relative;
            const known=Number.isFinite(lon) && Number.isFinite(lat) && Math.abs(lon)<=180 && Math.abs(lat)<=90;
            const datum=Number.isFinite(alt)?alt:Number.isFinite(rel)?p.z-rel:null;
            // Never turn a missing/stale landed flag at cruising height into a flying platform.
            const nearGround=!Number.isFinite(rel) || Math.abs(rel)<(sample.armed?1.5:4);
            parked=sample.flying===false && (nearGround || (parked && !sample.armed));
            if(Number.isFinite(alt) || base===null || (parked && Number.isFinite(datum)))base=datum;
            if(known && Number.isFinite(base))home=project(lon,lat,base);
            if(parked){
                // A remote or stale RTL location must never move the aircraft.
                const nearby=home && Math.hypot(home.x-p.x,home.y-p.y)<1.35;
                site=(nearby?home:p).clone();
                site.z=p.z;
                if(base===null)base=p.z;
            }else if(!site && home){
                // Joining an airborne vehicle without Home must not invent a launch site.
                site=home.clone();
            }
            return base;
        }
        function align(mesh,vehicle,airframe) {
            mesh.position.set(0,0,0);
            if(!site)return;
            root.position.copy(site);
            if(parked){
                if(!home || site.x!==home.x || site.y!==home.y ||
                    Math.hypot(root.position.x-vehicle.position.x,root.position.y-vehicle.position.y)>1.35)
                    root.position.copy(vehicle.position);
                root.position.z=vehicle.position.z;
            }
            // Follow the deck vertically while preserving the reported RTL coordinates.
            if(home && site.x===home.x && site.y===home.y)home.z=root.position.z;
            const dz=vehicle.position.z-root.position.z;
            if(!parked && (dz< -1.5 || dz>=1.5 ||
                Math.hypot(vehicle.position.x-site.x,vehicle.position.y-site.y)>radius))return;
            // Apply the offset along world up only, even with non-zero pitch and roll.
            // Support bounds are in the two imported models' metre-scaled local frames.
            up.set(0,0,1).applyQuaternion(inverse.copy(vehicle.quaternion).invert());
            const wing=airframe==='Q3000';
            const lift=(wing ? .410 : .43949)*up.z + (wing ? .234 : .28345)*Math.abs(up.x)
                + (wing ? (up.y>0 ? .213 : .295) : .25251)*Math.abs(up.y);
            const fade=parked?1:1-T.MathUtils.smoothstep(dz,0,1.5);
            mesh.position.copy(up).multiplyScalar(Math.max(0,lift)*fade-Math.min(dz,0));
        }
        function show(visible){
            root.visible=!!(visible && site);
            if(!root.visible)return;
            if(!legs)legs=build(T,root);
            legs.scale.z=Math.max(.25,root.position.z+1.2);
        }
        return {observe,reset,align,show,get home(){return home;},get parked(){return parked;},
            get footprint(){return root.visible?root.position:null;}};
    }
    global.MagTwinHome={create,radius,bevel};
})(window);
