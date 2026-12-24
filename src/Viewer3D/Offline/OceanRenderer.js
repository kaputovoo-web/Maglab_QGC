// ENU metres. The surface and chart datum here are illustrative, never a navigation chart.
(function (global) {
    'use strict';
    const skyShader = `
        varying vec3 ray;
        uniform vec3 sun;
        uniform float clock;
        float hash(vec2 p) { return fract(sin(dot(p,vec2(41.31,289.1)))*43758.54); }
        float noise(vec2 p) {
            vec2 i=floor(p), f=fract(p);
            f=f*f*(3.-2.*f);
            return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
                       mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
        }
        void main() {
            vec3 d=normalize(ray);
            float z=max(d.z,0.);
            vec3 haze=vec3(.76,.87,.91);
            vec3 sky=mix(haze,vec3(.085,.40,.78),1.-exp(-3.9*z));
            float glow=max(dot(sun,d),0.);
            vec2 p=d.xy/(z+.035)*2.+vec2(clock*.006,0.);
            float cloud=noise(p)*.5+noise(p*2.1)*.28+noise(p*4.4)*.15+noise(p*9.)*.07;
            sky=mix(sky,vec3(.98,.985,1.),.52*smoothstep(.53,.83,cloud)*smoothstep(.03,.22,z));
            sky+=vec3(1.,.93,.7)*(.21*pow(glow,20.)+.45*pow(glow,480.)+.7*smoothstep(.99976,.99991,glow));
            gl_FragColor=vec4(sky,1.);
        }`;
    const wave = `
        uniform float clock, amplitude, quality;
        vec3 wave(vec2 p, vec2 k, float t, float h) {
            float a=dot(p,k)+t*clock;
            return vec3(k*cos(a), sin(a))*h;
        }
        vec3 swell(vec2 p) {
            return amplitude*(wave(p,vec2(.20,.28),-.71,.65)
                +wave(p,vec2(-.51,.26),1.08,.26)+wave(p,vec2(.77,-1.1),-1.65,.09));
        }`;
    const waterVertex = wave + `
        varying vec3 vWorld;
        void main() {
            vec3 p=(modelMatrix*vec4(position,1.)).xyz;
            float dist=length(p.xy-cameraPosition.xy);
            p.z+=swell(p.xy).z*(1.-smoothstep(55.,140.,dist));
            vWorld=p;
            gl_Position=projectionMatrix*viewMatrix*vec4(p,1.);
        }`;
    const waterFragment = wave + `
        uniform vec3 sun;
        uniform float opacity,reflection,depth,mist;
        uniform vec4 launchSite;
        varying vec3 vWorld;
        void main() {
            // Keep the landing surface dry even when AMSL is close to zero.
            // The displacement outside the chamfered deck is unchanged.
            vec2 delta=abs(vWorld.xy-launchSite.xy);
            if(max(delta.x,delta.y)<launchSite.z && delta.x+delta.y<launchSite.w)discard;
            vec3 v=cameraPosition-vWorld;
            float distanceToEye=max(.001,length(v));
            v/=distanceToEye;
            vec2 p=vWorld.xy;
            vec2 s=swell(p+.72*sin(p.yx*.42+clock*.2)+1.12*sin(p*.21)).xy;
            s*=1.-smoothstep(130.,830.,distanceToEye);
            float nearDetail=1.-smoothstep(30.,190.,distanceToEye);
            if(quality>.5 && nearDetail>0.) {
                vec2 q=p+.12*sin(p.yx*2.3+clock*.35);
                s+=amplitude*nearDetail*(wave(q,vec2(6.,3.7),-3.,.034).xy
                    +wave(p,vec2(-4.,8.7),3.8,.022).xy);
                if(quality>1.5) s+=amplitude*nearDetail*wave(q,vec2(-19.,16.),-5.2,.007).xy;
            }
            vec3 n=normalize(vec3(-s,1.));
            vec3 r=reflect(-v,n);
            float fresnel=pow(1.-clamp(abs(dot(v,n)),0.,1.),4.);
            float light=max(0.,dot(r,sun));
            float glint=pow(light,160.)+.18*pow(light,16.);
            // Lighter blue-green at close range, deep cobalt towards the horizon.
            float offshore=smoothstep(0.,105.,depth*.03+distanceToEye*.34);
            vec3 water=mix(vec3(.035,.57,.70),vec3(.021,.24,.455),offshore);
            water*=.66+.53*dot(sun,n);
            vec3 sky=mix(vec3(.76,.87,.91),vec3(.14,.45,.76),smoothstep(0.,.8,r.z));
            vec3 color=mix(water,sky,reflection*(.12+.72*fresnel));
            color+=reflection*glint*vec3(.94,.89,.74)*.8;
            // Keep the overhead view clear at all survey scales.
            float fog=.32*smoothstep(2500.,30000.,distanceToEye)*fresnel*mist;
            color=mix(color,vec3(.76,.87,.91),fog);
            // A bright window overhead disappears at grazing angles underwater.
            float dive=smoothstep(0.,.55,-cameraPosition.z);
            float overhead=smoothstep(.56,.76,-dot(v,n));
            vec3 ceiling=mix(vec3(.018,.245,.375),vec3(.55,.91,.92),overhead);
            ceiling+=vec3(.11,.23,.23)*smoothstep(.35,.86,dot(n,sun));
            ceiling=mix(ceiling,vec3(.018,.105,.205),1.-exp(-.043*distanceToEye));
            float coverage=opacity+(1.-opacity)*fresnel*min(1.,opacity*2.)*.85;
            gl_FragColor=vec4(mix(color,ceiling,dive),mix(mix(coverage,1.,fog),min(1.,opacity*2.3),dive));
        }`;

    function create(T, scene) {
        const root = new T.Group();
        root.name = 'OceanReference';
        scene.add(root);
        const uniforms = {
            launchSite:{value:new T.Vector4(0,0,0,0)},
            clock: { value: 0 }, quality: { value: 1 }, amplitude: { value: .16 },
            mist: { value: 1 }, reflection: { value: 1 }, opacity: { value: .43 }, depth: { value: 120 },
            sun: { value: new T.Vector3(-.45,.79,.41).normalize() }
        };
        const sky = new T.Mesh(new T.SphereGeometry(1, 32, 16), new T.ShaderMaterial({
            side: T.BackSide, depthWrite: false, depthTest: false, uniforms,
            vertexShader: `varying vec3 ray;
                void main(){ray=position;gl_Position=projectionMatrix*vec4(mat3(viewMatrix)*position,1.);gl_Position.z=.999*gl_Position.w;}`,
            fragmentShader: skyShader
        }));
        sky.frustumCulled = false;
        sky.renderOrder = -100;
        root.add(sky);
        const water = new T.Mesh(new T.BufferGeometry(), new T.ShaderMaterial({
            side: T.DoubleSide, transparent: true, depthWrite: false, uniforms,
            vertexShader: waterVertex, fragmentShader: waterFragment
        }));
        // Single continuous exponentially spaced grid. Wave phase is evaluated in world space.
        let quality = -1;
        function setQuality(level) {
            if (level === quality) return;
            quality = uniforms.quality.value = level;
            const n = [96, 192, 320][level];
            const geometry = new T.PlaneGeometry(2, 2, n, n);
            const pos = geometry.attributes.position;
            const spread = a => 45*a + 260*a**3 + 105000*a**15;
            for (let i=0; i<pos.count; ++i) pos.setXY(i,spread(pos.getX(i)),spread(pos.getY(i)));
            water.geometry.dispose();
            water.geometry = geometry;
        }
        setQuality(1);
        water.frustumCulled = false;
        water.renderOrder = 5;
        root.add(water);
        const floor = new T.Mesh(new T.PlaneGeometry(220000,220000),
            new T.ShaderMaterial({
                uniforms, depthWrite:false,
                vertexShader:`
                    varying vec2 seabed;
                    void main() {
                        seabed=(modelMatrix*vec4(position,1.)).xy;
                        gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.);
                    }`,
                fragmentShader:`
                    uniform float clock, amplitude, quality;
                    varying vec2 seabed;
                    void main() {
                        float dist=length(seabed-cameraPosition.xy);
                        float dive=smoothstep(0.,2.,-cameraPosition.z);
                        float detail=1.-smoothstep(8.,48.,dist);
                        vec3 sand=vec3(.36,.44,.395);
                        if(quality>.5 && detail>0.) {
                            vec2 p=seabed;
                            float phase=p.y*7.+sin(p.x*1.3+p.y)+.45*sin(p.x*2.1);
                            float ripple=sin(phase)+.35*sin(phase*2.);
                            vec2 q=p+.5*sin(p.yx*1.9+clock*.42);
                            float web=sin(q.x*2.+clock*.6)+sin(q.y*2.7-clock*.37);
                            float caustic=1.-smoothstep(.0,.32,abs(web));
                            sand+=vec3(.068,.072,.06)*detail*(ripple+caustic*min(1.,amplitude*5.));
                        }
                        vec3 bed=mix(vec3(.035,.20,.32),sand,.88*dive);
                        vec3 deep=mix(vec3(.008,.08,.16),vec3(.018,.105,.205),dive);
                        gl_FragColor=vec4(mix(deep,bed,exp(-dist*mix(.012,.048,dive))),1.);
                    }`
            }));
        // Background only. A 220 km triangle must never own the depth of a metre-scale tile.
        floor.renderOrder=-90;
        floor.position.z = -uniforms.depth.value;
        root.add(floor);
        const grid = new T.GridHelper(600,120,0x6199b2,0x376783);
        grid.material.transparent = true;
        grid.material.opacity = .44;
        grid.material.depthWrite = false;
        grid.rotation.x = Math.PI/2;
        grid.position.z = floor.position.z+.02;
        grid.renderOrder = 2;
        root.add(grid);
        const fog = new T.FogExp2(0xbfdce6,.00032);
        const below = new T.Color(0x041b34), haze = new T.Color(0xbfdce6);
        function update(camera, dt, options, pad) {
            setQuality(options.quality);
            const analysis = options.style === 'analysis';
            const natural = options.style === 'natural';
            const dive = T.MathUtils.smoothstep(-camera.position.z,0,1.8);
            const transparency = options.opacity;
            uniforms.clock.value += dt;
            uniforms.amplitude.value = analysis ? 0 : options.wave;
            const site=uniforms.launchSite.value;
            if(pad && pad.z<=uniforms.amplitude.value && camera.position.z>=pad.z) {
                const {radius,bevel}=global.MagTwinHome;
                site.set(pad.x,pad.y,radius,2*radius-bevel);
            }else site.set(0,0,0,0);
            uniforms.reflection.value = options.reflection && quality ? (natural ? .96 : analysis ? 0 : .64) : 0;
            uniforms.opacity.value = (natural ? .97 : analysis ? .12 : .56)*transparency;
            water.visible = options.water;
            floor.visible = options.floor;
            grid.visible = !natural && options.grid;
            grid.material.opacity = .4 - .22*dive;
            sky.visible = dive<1;
            scene.background = below;
            scene.fog = fog;
            fog.color.copy(haze).lerp(below,dive);
            uniforms.mist.value=options.fog;
            fog.density = dive*.047;
            water.position.set(camera.position.x,camera.position.y,0);
            floor.position.set(camera.position.x,camera.position.y,floor.position.z);
            grid.position.x = Math.round(camera.position.x/5)*5;
            grid.position.y = Math.round(camera.position.y/5)*5;
        }
        return { root, update, surfaceZ: 0, floorZ: floor.position.z,
            waveAt(x,y) {
                const t=uniforms.clock.value;
                return uniforms.amplitude.value*(.65*Math.sin(.20*x+.28*y-.71*t)
                    +.26*Math.sin(-.51*x+.26*y+1.08*t)+.09*Math.sin(.77*x-1.1*y-1.65*t));
            }
        };
    }
    global.OceanRenderer = {create};
})(window);
