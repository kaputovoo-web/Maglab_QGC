// Isolated synthetic survey from MagTwin_3D.html. All positions are local,
// never geographic observations. Nothing here writes Vehicle or probe data.
(function (global) {
    'use strict';
    const speed = 3.4, leg = 48 + 3 * Math.PI, duration = (leg * 5 + 48) / speed;

    const rad=Math.PI/180, w2=1-.0066943799901413165*Math.sin(35.8*rad)**2;
    const east=6378137*rad*Math.cos(35.8*rad)/Math.sqrt(w2);
    const north=6378137*rad*(1-.0066943799901413165)/w2**1.5;
    const coordinates=p=>({lon:120.4+p.x/east,lat:35.8+p.y/north});
    function sample(t) {
        const distance = t * speed;
        const row = Math.min(5, Math.floor(distance / leg));
        const direction = row % 2 ? -1 : 1;
        const along = distance - row * leg;
        const turn = Math.max(0, along - 48) / 3;
        const x = direction * (-24 + Math.min(along, 48) + 3 * Math.sin(turn));
        const y = 13 - row * 6 - 3 * (1 - Math.cos(turn));
        const z = 18 + 0.24 * Math.sin(t * 0.84);
        const peak = (u, v, w) => Math.exp(-((x - u) ** 2 + (y - v) ** 2) / (w * w));
        const field = 42 * peak(14, 10, 6.4) - 31 * peak(21, 9, 5)
            - 32 * peak(-7, -8, 4.5) + 48 * peak(-13.7, -8, 4.8)
            + 7 * peak(-18, 8, 9) - 5 * peak(8, -14, 7) + 1.35 * Math.sin(x * 0.31 + y * 0.47);
        return { x, y, z, field, yaw: -direction * (Math.PI / 2 + turn),
            roll: direction * 0.3 * Math.sin(turn) + 0.045 * Math.sin(t * 0.97) };
    }

    function create(THREE, scene, release, ocean) {
        const root = new THREE.Group();
        root.name = 'Marine_DEMO';
        let uav, survey;
        function dispose() {
            if (survey) survey.dispose();
            if (uav) uav.dispose();
            release(root);
        }
        try {
            const ship = global.MagTwinModels.createDemoMesh(THREE, 'S');
            root.add(ship);
            // An unclassified demo point has no model, magnetic moment or measured depth.
            const target = new THREE.Group();
            target.name='DemoAnomaly';
            root.add(target);
            uav = global.MagTwinModels.createVehicle(THREE);
            root.add(uav.root);
            survey = global.MagTwinSurvey.create(THREE, root, (x, y, z) => ({ x, y, z }), () => ocean.surfaceZ, true);
            scene.add(root);
            let elapsed = 0, count = 0;
            const settings = {draft:2.15,speed:.12,heading:110*rad,
                shipLon:120.40030,shipLat:35.79982,targetLon:120.399867,targetLat:35.799928};
            let dx=0,dy=0;
            const trail = new THREE.Line(new THREE.BufferGeometry().setFromPoints([
                new THREE.Vector3(),new THREE.Vector3()
            ]), new THREE.LineBasicMaterial({color:0xb8e4e5,transparent:true,opacity:.62}));
            trail.frustumCulled=false;
            root.add(trail);
            function step(dt) {
                elapsed += dt;
                if (elapsed > duration) {
                    elapsed = count = dx = dy = 0;
                    survey.reset();
                }
                while (count * 0.18 <= elapsed) {
                    const p = sample(count * 0.18);
                    survey.append([{ seq: count, ms: count * 180, lon: p.x, lat: p.y, alt: p.z,
                        a: 50000 + p.field, b: 49500, vector: false, fix: 3, yaw: -p.yaw*180/Math.PI, pitch:-.05*180/Math.PI, roll:p.roll*180/Math.PI, source: "DEMO" }]);
                    ++count;
                }
                const pose = sample(elapsed);
                uav.root.position.set(pose.x, pose.y, pose.z);
                uav.root.rotation.set(-0.05, pose.roll, pose.yaw, 'ZXY');
                uav.tick(dt, true, true);
                const a = Math.PI/2-settings.heading;
                const sx=(settings.shipLon-120.4)*east, sy=(settings.shipLat-35.8)*north;
                dx+=dt*settings.speed*Math.cos(a);
                dy+=dt*settings.speed*Math.sin(a);
                const x=sx+dx, y=sy+dy;
                const h=ocean.waveAt(x,y);
                ship.position.set(x,y,h-settings.draft);
                const slope=angle=>(ocean.waveAt(x+3*Math.cos(angle),y+3*Math.sin(angle))-
                    ocean.waveAt(x-3*Math.cos(angle),y-3*Math.sin(angle)))/6;
                ship.rotation.set(slope(a+Math.PI/2),-slope(a),a,'ZXY');
                trail.geometry.attributes.position.setXYZ(0,sx,sy,.1);
                trail.geometry.attributes.position.setXYZ(1,x,y,h+.1);
                trail.geometry.attributes.position.needsUpdate=true;
                target.position.set((settings.targetLon-120.4)*east,(settings.targetLat-35.8)*north,.12);
                return elapsed*1000;
            }
            step(0);
            return { ship, target, trail, settings, coordinates, aircraft: uav.root, survey, step, dispose,
                get time() { return elapsed*1000; } };
        } catch (error) {
            dispose();
            throw error;
        }
    }
    global.MagTwinMarine = Object.freeze({ create });
})(window);
