// UAV_Upright.blend export from MagTwin_3D.html. Local axes: right, forward, up (metres).
(function (global) {
    'use strict';

    function binary(base64) {
        const text = global.atob(base64);
        const bytes = new Uint8Array(text.length);
        for (let i = 0; i < text.length; ++i) bytes[i] = text.charCodeAt(i);
        return new DataView(bytes.buffer);
    }

    function geometry(THREE, src) {
        const vertices = binary(src.vertices);
        const indices = binary(src.indices);
        const positions = new Float32Array(3 * src.n);
        // Preserve the export's display colours in the offline viewer's linear output pipeline.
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
            vertexColors: true, shininess: 33, side: THREE.DoubleSide
        });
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
                const mesh = new THREE.Mesh(geometry(THREE, src), material);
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
    // Mesh-derived centres of the two housings, not surveyed GNSS lever arms.
    function probes(T, position, attitude) {
        return [-.57,.57].map(x => new T.Vector3(x,0,-.283).applyQuaternion(attitude).add(position));
    }
    global.MagTwinModels = Object.freeze({ createVehicle, createDemoMesh, geometry, probes });
})(window);
