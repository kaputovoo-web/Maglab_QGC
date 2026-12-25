// Visual launch site in ENU metres. No change to the autopilot's Home or altitude Facts.
(function(global) {
    'use strict';
    const radius=3.2, bevel=.84;
    const corners=[[-1,-1],[1,-1],[1,1],[-1,1]];
    const outline=[[-radius+bevel,-radius],[radius-bevel,-radius],[radius,-radius+bevel],
        [radius,radius-bevel],[radius-bevel,radius],[-radius+bevel,radius],[-radius,radius-bevel],[-radius,-radius+bevel]];

    // One static 1024 px texture for the deck, painted markings and local emblems.
    function deckPaint(T) {
        const canvas=document.createElement('canvas');
        canvas.width=canvas.height=1024;
        const c=canvas.getContext('2d');
        c.translate(512,512);
        const white='#f6fffc', mint='#affeeb', amber='#ffd06a', trim='#168b84';
        function gradient(y,top,bottom) {
            const g=c.createLinearGradient(0,-y,0,y);
            g.addColorStop(0,top);
            g.addColorStop(1,bottom);
            return g;
        }
        function rim(scale,width,color) {
            c.beginPath();
            for(const [x,y] of outline)c.lineTo(x*scale,y*scale);
            c.closePath();c.lineWidth=width;c.strokeStyle=color;c.stroke();
        }
        function disc(x,r,color) {
            c.beginPath();c.arc(x,0,r,0,2*Math.PI);c.fillStyle=color;c.fill();
        }
        function arc(r,start,end,width,color) {
            c.beginPath();c.arc(0,0,r,start,end);c.lineWidth=width;c.strokeStyle=color;c.stroke();
        }
        // Sea-glass panels. Keep the survey contours outside the central landing mark.
        c.fillStyle=gradient(512,'#87e2ce','#42bfb0');
        c.fillRect(-512,-512,1024,1024);
        for(const sign of [-1,1]){
            c.save();c.scale(sign,sign);
            c.lineWidth=2;c.strokeStyle='rgba(232,255,251,.30)';
            for(let j=0;j<9;j++){
                const y=326+j*13;
                c.beginPath();c.moveTo(-470,y);
                c.bezierCurveTo(-242,y-137+j*8,-150,y+77-j*7,52,y-10);
                c.bezierCurveTo(230,y-85+j*6,264,y+37,468,y-6);
                c.stroke();
            }
            c.restore();
        }
        rim(156,34,trim);
        rim(153,5,white);
        rim(148,2,'#238f88');
        for(let i=0;i<4;i++){
            c.rotate(Math.PI/2);
            for(const x of [-270,132]){
                c.fillStyle=trim;
                c.fillRect(x,-497,138,24);
                c.fillStyle=mint;
                c.fillRect(x+6,-489,126,8);
            }
            c.save();c.translate(408,-408);c.rotate(Math.PI/4);
            c.fillStyle=trim;c.fillRect(-81,-12,162,28);
            c.fillStyle=amber;
            for(let j=-2;j<=2;j++)c.fillRect(j*30-9,-9,18,21);
            c.restore();
        }

        // The central field has enough contrast for the H from a low chase camera.
        disc(0,288,'#d6fff1');
        disc(0,280,gradient(280,'#14ab9e','#057b79'));
        arc(266,0,2*Math.PI,2,mint);
        arc(209,0,2*Math.PI,2,'#7edfd1');
        for(let i=0;i<4;i++){
            c.rotate(Math.PI/2);
            arc(239,.108,Math.PI/2-.108,18,white);
            c.fillStyle=amber;
            c.beginPath();c.moveTo(0,-220);c.lineTo(-18,-255);c.lineTo(18,-255);c.fill();
        }
        c.fillStyle=white;
        c.fillRect(-104,-133,51,266);c.fillRect(53,-133,51,266);c.fillRect(-60,-23,120,46);

        const texture=new T.CanvasTexture(canvas);
        texture.anisotropy=8;
        const pending=new Set();
        // Let each badge arrive independently. The deck stays usable if an asset is unavailable.
        function badge(x,src,paint){
            const image=new Image();
            pending.add(image);
            image.onerror=()=>pending.delete(image);
            image.onload=()=>{
                pending.delete(image);
                disc(x,86,'#238f88');
                disc(x,83,'#bcfae9');
                disc(x,76,white);
                c.imageSmoothingQuality='high';
                paint(image,x);
                texture.needsUpdate=true;
            };
            image.src=src;
        }
        texture.addEventListener('dispose',()=>{
            for(const image of pending)image.onload=image.onerror=null;
            pending.clear();
        });
        const heu=global.location?.protocol==='qrc:'?'/maglab/heu.svg':'../../Maglab/Images/heu.svg';
        badge(-380,heu,(image,x)=>c.drawImage(image,x-71,-71,142,142));
        // The upper portion of the original 1122 × 906 lockup contains the HYH symbol.
        badge(380,'HYH.webp',(image,x)=>c.drawImage(image,274,18,576,576,x-62,-62,124,124));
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
        const teal=new T.MeshPhongMaterial({color:0x137b75,shininess:26});
        const alloy=new T.MeshPhongMaterial({color:0x83c9bc,shininess:48});
        const light=new T.MeshBasicMaterial({color:0x9affeb});
        function band(low,high,scale,material){
            const layer=new T.Mesh(rim,material);
            layer.position.z=low;
            layer.scale.set(scale,scale,high-low);
            root.add(layer);
        }
        band(-.075,-.003,1,alloy);
        band(-.11,-.075,.993,light);
        band(-.33,-.11,.99,teal);
        band(-.385,-.33,.95,alloy);
        const legs=new T.Group();
        legs.position.z=-.385;
        const column=new T.CylinderGeometry(.2,.24,1,12);
        column.rotateX(Math.PI/2);
        for(const [x,y] of corners){
            const pile=new T.Mesh(column,teal);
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
