// Render a still from an independent orbit camera only when its view changes.
// Reuse the world WebGL context, before the normal scene clears the framebuffer.
(function (global) {
    'use strict';
    function create(T,el,pool){
        const canvas=el('modelPreview'), context=canvas.getContext('2d');
        const scene=new T.Scene(), camera=new T.OrthographicCamera(-1,1,1,-1,.001,2000);
        // The preview canvas multiplies over the light catalog surface.
        scene.background=new T.Color(0xffffff);
        const key=new T.DirectionalLight(0xfff6e8,.95), rim=new T.DirectionalLight(0xabebff,.55);
        key.position.set(3,-4,7);
        rim.position.set(-4,3,4);
        scene.add(new T.AmbientLight(0xe9f5ff,.65),key,rim);
        camera.up.set(0,0,1);
        const size=new T.Vector3(), center=new T.Vector3(), origin=new T.Vector3();
        let mesh=null, azimuth=0, elevation=0, zoom=1, drag=null, dirty=false, w=0,h=0;
        function reset(){
            const kind=mesh?.userData.kind;
            azimuth=2.06-(global.MagTwinTargets.catalog[kind]?.bow||0)*Math.PI/180;
            elevation=.37;
            zoom=1;
            dirty=true;
        }
        function scale(factor){
            zoom=T.MathUtils.clamp(zoom*factor,.4,6);
            dirty=true;
        }
        function clear(){
            drag=null;
            pool.release(mesh);
            mesh=null;
            canvas.hidden=el('previewTools').hidden=true;
            el('modelInfo').textContent='';
            context.clearRect(0,0,canvas.width,canvas.height);
        }
        function show(kind){
            mesh=pool.acquire(kind);
            mesh.geometry.boundingBox.getCenter(center);
            mesh.geometry.boundingBox.getSize(size);
            mesh.position.copy(center).negate();
            scene.add(mesh);
            canvas.hidden=el('previewTools').hidden=false;
            const dims=[Math.max(size.x,size.y),Math.min(size.x,size.y),size.z];
            el('modelInfo').textContent=dims.map(n=>n.toFixed(n<1?2:1)).join(' × ')+' m';
            reset();
        }
        function render(renderer){
            if(!mesh)return;
            const width=canvas.clientWidth, height=canvas.clientHeight;
            if(!width||!height||(!dirty && w===width && h===height))return;
            dirty=false; w=width; h=height;
            const radius=size.length()/2, aspect=w/h;
            const horizontal=3*radius*Math.cos(elevation);
            camera.position.set(horizontal*Math.sin(azimuth),-horizontal*Math.cos(azimuth),3*radius*Math.sin(elevation));
            camera.lookAt(origin);
            // Use the projected bounds of the unscaled model. Never resize world geometry.
            const span=Math.abs(Math.cos(azimuth))*size.x+Math.abs(Math.sin(azimuth))*size.y;
            const vertical=Math.abs(Math.sin(elevation))*(Math.abs(Math.sin(azimuth))*size.x+
                Math.abs(Math.cos(azimuth))*size.y)+Math.cos(elevation)*size.z;
            const extent=Math.max(span/aspect/.86,vertical/.65,radius*.75)/2/zoom;
            camera.left=-extent*aspect; camera.right=extent*aspect;
            camera.top=extent; camera.bottom=-extent;
            camera.updateProjectionMatrix();
            const viewport=renderer.getViewport(new T.Vector4());
            const scissor=renderer.getScissor(new T.Vector4()), test=renderer.getScissorTest();
            const pixel=renderer.getPixelRatio();
            const pw=Math.floor(w*pixel), ph=Math.floor(h*pixel);
            if(canvas.width!==pw||canvas.height!==ph){canvas.width=pw;canvas.height=ph;}
            try{
                renderer.setViewport(0,0,w,h);
                renderer.setScissor(0,0,w,h);
                renderer.setScissorTest(true);
                renderer.render(scene,camera);
                context.drawImage(renderer.domElement,0,renderer.domElement.height-ph,pw,ph,0,0,pw,ph);
            }finally{
                renderer.setViewport(viewport);
                renderer.setScissor(scissor);
                renderer.setScissorTest(test);
            }
        }
        function rotate(dx,dy){
            azimuth-=dx*.012;
            elevation=T.MathUtils.clamp(elevation+dy*.012,-1.54,1.54);
            dirty=true;
        }
        canvas.addEventListener('pointerdown',e=>{
            if(e.button!==0||drag)return;
            canvas.setPointerCapture(e.pointerId);
            drag={id:e.pointerId,x:e.clientX,y:e.clientY};
        });
        canvas.addEventListener('pointermove',e=>{
            if(drag?.id!==e.pointerId)return;
            rotate(e.clientX-drag.x,e.clientY-drag.y);
            drag.x=e.clientX;drag.y=e.clientY;
        });
        for(const name of ['pointerup','pointercancel','lostpointercapture']){
            canvas.addEventListener(name,e=>{if(drag?.id===e.pointerId)drag=null;});
        }
        canvas.addEventListener('wheel',e=>{e.preventDefault();scale(Math.exp(-e.deltaY*.0015));},{passive:false});
        canvas.addEventListener('dblclick',reset);
        canvas.addEventListener('keydown',e=>{
            const delta={ArrowUp:[0,10],ArrowDown:[0,-10],ArrowLeft:[-10,0],ArrowRight:[10,0]}[e.key];
            if(!delta)return;
            e.preventDefault();rotate(...delta);
        });
        el('previewOut').onclick=()=>scale(1/1.25);
        el('previewIn').onclick=()=>scale(1.25);
        el('previewReset').onclick=reset;
        return {render,clear,show};
    }
    global.MagTwinPreview={create};
})(window);
