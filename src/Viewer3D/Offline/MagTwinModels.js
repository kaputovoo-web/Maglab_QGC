// UAV_Upright.blend export from MagTwin_3D.html. Local axes: right, forward, up (metres).
(function (global) {
    'use strict';

    function binary(base64) {
        const text = global.atob(base64);
        const bytes = new Uint8Array(text.length);
        for (let i = 0; i < text.length; ++i) bytes[i] = text.charCodeAt(i);
        return new DataView(bytes.buffer);
    }

    function geometry(THREE, src, carbon = false) {
        const vertices = binary(src.vertices);
        const indices = binary(src.indices);
        const positions = new Float32Array(3 * src.n);
        // The shared decoder also handles vessels and anomaly targets in their original colours.
        const colors = new Uint8Array(3 * src.n);
        const normals = src.normals ? new Int8Array(3 * src.n) : null;
        const stride = normals ? 12 : 10;
        const wide = src.n >= 65536;
        const index = wide ? new Uint32Array(src.count) : new Uint16Array(src.count);
        for (let i = 0; i < src.n; ++i) {
            for (let k = 0; k < 3; ++k) {
                const fraction = vertices.getUint16(stride * i + 2 * k, true) / 65535;
                positions[3 * i + k] = src.lo[k] + (src.hi[k] - src.lo[k]) * fraction;
                colors[3 * i + k] = vertices.getUint8(stride * i + 6 + k);
                if (normals) normals[3 * i + k] = vertices.getInt8(stride * i + 9 + k);
            }
            if (carbon) {
                // Keep the shading contrast between housings, struts and blades without retaining any paint.
                const j = 3 * i;
                const shade = 11 + Math.round((colors[j] + 2 * colors[j + 1] + colors[j + 2]) / 80);
                colors[j] = shade;
                colors[j + 1] = shade + 3;
                colors[j + 2] = shade + 7;
            }
        }
        for (let i = 0; i < index.length; ++i) {
            index[i] = wide ? indices.getUint32(i * 4, true) : indices.getUint16(i * 2, true);
            if (index[i] >= src.n) throw new Error('Invalid exported vertex index');
        }
        const result = new THREE.BufferGeometry();
        result.setAttribute('position', new THREE.BufferAttribute(positions, 3));
        result.setAttribute('color', new THREE.BufferAttribute(colors, 3, true));
        result.setIndex(new THREE.BufferAttribute(index, 1));
        if (normals) result.setAttribute('normal', new THREE.BufferAttribute(normals, 3, true));
        else result.computeVertexNormals();
        result.computeBoundingSphere();
        return result;
    }

    function createVehicle(THREE) {
        const root = new THREE.Group();
        root.name = 'UAV_Upright';
        // The Blender nose points along -Y. Keep the flight pose (+Y forward)
        // independent from this visual correction, including in demo and replay.
        const visual = new THREE.Group();
        visual.name = 'UAV_Upright_Visual';
        visual.rotation.z = Math.PI;
        root.add(visual);
        const material = new THREE.MeshPhongMaterial({
            vertexColors: true, shininess: 36, specular: 0x28313a, side: THREE.DoubleSide
        });
        // Local coordinates keep the weave attached to each moving blade. Fade at distance.
        material.onBeforeCompile = shader => {
            shader.vertexShader = 'varying vec2 carbonUV;\n' + shader.vertexShader.replace(
                '#include <begin_vertex>', `#include <begin_vertex>
                carbonUV = position.xy + position.z * vec2(.72, -.54);`);
            shader.fragmentShader = 'varying vec2 carbonUV;\n' + shader.fragmentShader.replace(
                '#include <color_fragment>', `#include <color_fragment>
                vec2 weave = vec2(carbonUV.x + carbonUV.y, carbonUV.x - carbonUV.y) * 380.;
                float detail = 1. - smoothstep(.65, 2.8, length(vViewPosition));
                diffuseColor.rgb *= 1. + .16 * detail * sin(weave.x) * sin(weave.y);`);
        };
        function dispose() {
            root.removeFromParent();
            for (const mesh of visual.children) mesh.geometry.dispose();
            visual.clear();
            material.dispose();
            root.clear();
        }
        try {
            for (const name of ['U', 'R1', 'R2', 'R3', 'R4']) {
                const src = global.MagTwinUAVData[name];
                const mesh = new THREE.Mesh(geometry(THREE, src, true), material);
                mesh.name = name;
                // Blade vertices are relative to their own hub, not the aircraft origin.
                mesh.position.fromArray(src.pivot);
                visual.add(mesh);
            }
        } catch (error) {
            dispose();
            throw error;
        }
        const rotors = visual.children.slice(1);
        return {
            root,
            tick(dt, armed, flying) {
                if (!armed || !root.visible) return;
                // Visual idle/flight phases only. No RPM telemetry is implied.
                const angle = dt * (flying ? 15 : 5);
                for (let i = 0; i < rotors.length; ++i) {
                    const rotation = rotors[i].rotation;
                    rotation.z = (rotation.z + (i % 2 ? angle : -angle)) % (2 * Math.PI);
                }
            },
            dispose
        };
    }
    function createDemoMesh(THREE, key) {
        if (key !== 'S' && key !== 'X') throw new Error('Unknown demo model');
        const mesh = new THREE.Mesh(geometry(THREE, global.MagTwinSceneData[key]),
            new THREE.MeshPhongMaterial({ vertexColors: true, shininess: 18, side: THREE.DoubleSide }));
        mesh.name = key === 'S' ? 'Coastal_Workboat_DEMO' : 'Target_450_R60_DEMO';
        mesh.userData.simulated = true;
        return mesh;
    }
    // Body axes of both models are right/forward/up. Q3000 offsets are from
    // the nose tip and the midline trailing edge of the inverted V in the mesh.
    const wingMounts=Object.freeze({nose:0.624,noseDown:0.064,tail:1.156,tailDown:-0.349});
    function probes(T,position,attitude,mounts=null){
        const local=mounts
            ? [[0,mounts.nose,-mounts.noseDown],[0,-mounts.tail,-mounts.tailDown]]
            : [[-.57,0,-.283],[.57,0,-.283]];
        return local.map(v=>new T.Vector3(...v).applyQuaternion(attitude).add(position));
    }
    global.MagTwinModels = Object.freeze({ createVehicle, createDemoMesh, geometry, probes, wingMounts });
})(window);
