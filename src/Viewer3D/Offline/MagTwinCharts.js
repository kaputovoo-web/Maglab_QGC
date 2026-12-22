// Shared transfer functions for profile, tiles, legend and plan view.
(function (global) {
    'use strict';
    const palettes = {
        MagLab: ['0D47A1','56B4E9','009E73','FFC107','D32F2F'],
        Diverging: ['1746c7','008cff','00ddeb','e8f0f2','ffd84a','ff872c','ef3340'],
        CoolWarm: ['3b4cc0','81a4fb','dddddd','f4987a','b40426'],
        RdBu: ['053061','4393c3','f7f7f7','d6604d','67001f'],
        Turbo: ['30123b','4675ed','1ae4b6','a4fc3c','faba39','e3440a','7a0403'],
        Viridis: ['440154','3b528b','21918c','5ec962','fde725'],
        Inferno: ['000004','57106e','bc3754','f98e09','fcffa4']
    };
    function lut(name, reverse, bands=30) {
        const colors = palettes[name].map(v => parseInt(v,16));
        if (reverse) colors.reverse();
        const table = new Uint8Array(3*bands);
        for (let i=0; i<bands; ++i) {
            const x=(i+.5)/bands*(colors.length-1), k=Math.min(colors.length-2,Math.floor(x));
            for (let j=0;j<3;++j) {
                const shift=16-8*j, a=colors[k]>>shift&255, b=colors[k+1]>>shift&255;
                table[3*i+j]=Math.round(a+(b-a)*(x-k));
            }
        }
        return table;
    }

    // Marching squares on pixel centres. Skip incomplete cells, including missing neighbours.
    function contours(T, step, x0, y0, side, field, ground, lines) {
        const vertices=[], levels=[];
        const finite=Number.isFinite;
        for (let y=0;y<side;++y) for(let x=0;x<side;++x) {
            const a=field(x,y);
            if (!finite(a)) continue;
            const b=field(x+1,y), c=field(x+1,y+1), d=field(x,y+1);
            if (!finite(b)||!finite(c)||!finite(d)) continue;
            const min=Math.min(a,b,c,d), max=Math.max(a,b,c,d);
            if (min===max) continue;
            const spacing=step;
            const x1=x+x0+.5, y1=y+y0+.5;
            for (let k=Math.floor(min/spacing)+1; k<=Math.min(Math.floor(max/spacing),Math.floor(min/spacing)+12); ++k) {
                const h=k*spacing, pts=[];
                function edge(u,v,s,t,dx,dy) {
                    if ((u<h)===(v<h)) return;
                    const f=(h-u)/(v-u), ex=x1+s+dx*f, ey=y1+t+dy*f;
                    pts.push([ex,ey,ground(ex,ey)+.12]);
                }
                edge(a,b,0,0,1,0); edge(b,c,1,0,0,1);
                edge(c,d,1,1,-1,0); edge(d,a,0,1,0,-1);
                if (pts.length===4 && ((a+b+c+d)/4<h)!==(a<h)) pts.push(pts.shift());
                for (const point of pts) {
                    if (!finite(point[2]) || vertices.length>=3*65536) continue;
                    vertices.push(...point);
                    const f=k%5===0?1:.78;
                    levels.push(h<0?.36:f, .88, h<0?1:.55);
                }
            }
        }
        const geo=lines.geometry;
        if (!geo.attributes.position || geo.attributes.position.array.length<vertices.length) {
            geo.dispose();
            lines.geometry = new T.BufferGeometry();
            const size=Math.max(96,2**Math.ceil(Math.log2(vertices.length||1)));
            for(const name of ['position','color']) lines.geometry.setAttribute(name,new T.BufferAttribute(new Float32Array(size),3));
        }
        for (const [name,array] of [['position',vertices],['color',levels]]) {
            lines.geometry.attributes[name].array.set(array);
            lines.geometry.attributes[name].needsUpdate=true;
        }
        lines.geometry.setDrawRange(0,2*Math.floor(vertices.length/6));
    }

    // Host receive-time interpolation only. The probe clock is not UTC-synchronised.
    function timeline(T) {
        const poses=[];
        function add(sample) {
            if (!Number.isFinite(sample.ms)) return;
            if (poses.length && sample.ms<=poses.at(-1).ms) {
                if (sample.ms===poses.at(-1).ms) return;
                poses.length=0;
            }
            poses.push(sample);
            if (poses.length>500) poses.splice(0,100);
        }
        function at(ms) {
            for(let i=poses.length-1;i>0;--i) {
                const a=poses[i-1],b=poses[i];
                if(a.ms>ms||b.ms<ms) continue;
                if(b.ms-a.ms>500 || a.session!==b.session) return null;
                const f=(ms-a.ms)/(b.ms-a.ms);
                const position=a.position.clone().lerp(b.position,f);
                const rotation=a.rotation.clone().slerp(b.rotation,f);
                return {position,rotation,relative:Number.isFinite(a.relative)&&Number.isFinite(b.relative)
                    ? a.relative+(b.relative-a.relative)*f : null};
            }
            return null;
        }
        return {add,at,clear(){poses.length=0;}};
    }
    global.MagTwinCharts={palettes,lut,contours,timeline};
})(window);
