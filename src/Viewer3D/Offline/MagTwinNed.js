// Fixed NED basis expressed in the scene's (east, north, up) coordinates.
// Project through the actual camera, including heading tracking and mode transitions.
(function(global){
    'use strict';
    const half=Math.PI/2;
    function create(T,canvas,rotate,align){
        const axes=[
            {letter:'X',name:'北',opposite:'南',color:'#ff6074',vector:new T.Vector3(0,1,0),yaw:Math.PI,pitch:0},
            {letter:'Y',name:'东',opposite:'西',color:'#9adf54',vector:new T.Vector3(1,0,0),yaw:half,pitch:0},
            {letter:'Z',name:'下',opposite:'上',color:'#52acff',vector:new T.Vector3(0,0,-1),yaw:0,pitch:-half}
        ];
        const ends=axes.flatMap(axis=>[1,-1].map(sign=>({axis,sign,x:0,y:0,z:0})));
        const ctx=canvas.getContext('2d'), inverse=new T.Quaternion(), point=new T.Vector3();
        const previous=new T.Quaternion();
        let hover=null,drag=null,dirty=true;
        function circle(x,y,r,fill,stroke,width){
            ctx.beginPath();ctx.arc(x,y,r,0,2*Math.PI);
            if(fill){ctx.fillStyle=fill;ctx.fill();}
            if(stroke){ctx.lineWidth=width;ctx.strokeStyle=stroke;ctx.stroke();}
        }
        function line(x,y,a,b,color,width){
            ctx.beginPath();ctx.moveTo(x,y);ctx.lineTo(a,b);
            ctx.strokeStyle=color;ctx.lineWidth=width;ctx.stroke();
        }
        function draw(camera){
            if(!dirty && 1-Math.abs(previous.dot(camera.quaternion))<1e-9)return;
            dirty=false;
            previous.copy(camera.quaternion);
            inverse.copy(previous).invert();
            for(const end of ends){
                point.copy(end.axis.vector).multiplyScalar(end.sign).applyQuaternion(inverse);
                end.x=point.x*44;end.y=-point.y*44;end.z=point.z;
            }
            ends.sort((a,b)=>a.z-b.z);
            ctx.setTransform(2,0,0,2,132,132);
            ctx.clearRect(-66,-66,132,132);
            const active=drag||hover;
            circle(0,0,64,active?'#061f31da':'#052738ad',active?'#b2f9f4b8':'#b2f9f46b',1);
            ctx.lineCap='round';
            for(let n=0;n<36;n++){
                const angle=n*Math.PI/18,x=Math.sin(angle),y=Math.cos(angle);
                const r=n%9?60:57;
                line(x*r,y*r,x*61,y*61,n%9?'#c9eafa4d':'#e2fafac4',1);
            }
            for(const {x,y,axis,sign} of ends){
                if(sign===1)line(0,0,x,y,axis.color,3.5);
                else line(0,0,x,y,axis.color+'54',1.5);
            }
            circle(0,0,3.5,'#e9ffff','#07283a',1);
            ctx.font='bold 15px system-ui,sans-serif';
            ctx.textAlign='center';ctx.textBaseline='middle';
            for(const end of ends){
                const {axis,sign,x,y}=end;
                // At the poles the two ends coincide. Label the visible end once.
                const axial=Math.hypot(x,y)<10;
                if(axial && end.z<0)continue;
                const front=sign>0, hot=end===hover, r=front?12:9;
                if(hot)circle(x,y,r+3,null,'#f0ffff',1.5);
                circle(x,y,axial?12:r,front?axis.color:'#0926359e',front?'#edffff73':axis.color,front?1:2);
                if(front||axial){
                    ctx.fillStyle=front?'#061f2e':axis.color;
                    ctx.font=front?'bold 15px system-ui,sans-serif':'bold 12px system-ui,sans-serif';
                    ctx.fillText((front?'':'−')+axis.letter,x,y+.6);
                }
            }
        }
        function local(e){
            const rect=canvas.getBoundingClientRect();
            return {x:(e.clientX-rect.left)*132/rect.width-66,y:(e.clientY-rect.top)*132/rect.height-66};
        }
        function hit(p){
            // Closest visible end wins when projecting along an axis.
            for(let i=ends.length-1;i>=0;i--){
                const q=ends[i];
                if(q.z<0 && Math.hypot(q.x,q.y)<10)continue;
                if(Math.hypot(q.x-p.x,q.y-p.y)<=13)return q;
            }
            return null;
        }
        function snap(end){
            const {axis,sign}=end;
            const yaw=axis.pitch?0:axis.yaw-(sign<0?Math.PI:0);
            align(yaw,axis.pitch*sign);
        }
        canvas.addEventListener('pointerdown',e=>{
            if(e.button!==0 || drag)return;
            const p=local(e);
            drag={...p,id:e.pointerId,moved:false,selected:hit(p)};
            canvas.setPointerCapture(e.pointerId);
            dirty=true;
        });
        canvas.addEventListener('pointermove',e=>{
            const p=local(e);
            if(!drag){
                const q=hit(p);
                if(hover===q)return;
                dirty=true;hover=q;
                canvas.title=q?'从'+(q.sign>0?q.axis.name:q.axis.opposite)+'侧观察 · '+(q.sign>0?'+':'−')+q.axis.letter:
                    '拖动旋转 · 点轴对齐 · X 北 / Y 东 / Z 下';
                return;
            }
            if(drag.id!==e.pointerId)return;
            const dx=p.x-drag.x, dy=p.y-drag.y;
            if(!drag.moved && Math.hypot(dx,dy)<3)return;
            drag.moved=true;drag.x=p.x;drag.y=p.y;
            hover=null;
            rotate(-dx*.019,dy*.019);
        });
        function endDrag(e){
            if(drag?.id!==e.pointerId)return;
            if(e.type==='pointerup'&&!drag.moved&&drag.selected)snap(drag.selected);
            drag=hover=null;dirty=true;
        }
        for(const type of ['pointerup','pointercancel','lostpointercapture'])canvas.addEventListener(type,endDrag);
        canvas.addEventListener('pointerleave',()=>{hover=null;dirty=true;});
        canvas.addEventListener('keydown',e=>{
            const delta={ArrowUp:[0,1],ArrowDown:[0,-1],ArrowLeft:[1,0],ArrowRight:[-1,0]}[e.key];
            if(delta)rotate(delta[0]*Math.PI/12,delta[1]*Math.PI/12);
            else if(e.key==='Home')align(0,half);
            else return;
            e.preventDefault();
        });
        return {draw};
    }
    global.MagTwinNed={create};
})(window);
