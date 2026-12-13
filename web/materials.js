import * as THREE from "three";

export const colors = {
  "Signal orange": "#ff7123", "Cobalt blue": "#5783da", "Sea green": "#44aa9b",
  "Sand": "#d8b17b", "Aluminum": "#c5cdd6", "Graphite": "#515a67",
};

const vertexShader = `
  varying vec3 p;
  varying vec3 n;
  void main() {
    p = position;
    n = normal;
    gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.);
  }`;

// The model is axis-aligned in millimeters. Use the known plate and cylinder
// dimensions for soft contact shading without a shadow map or an HDR asset.
export function createMaterials() {
  const uniforms = {
    size: { value: new THREE.Vector3() },
    boss: { value: new THREE.Vector2() },
    hole: { value: 0 },
    tint: { value: new THREE.Color() },
    grid: { value: true },
    shadow: { value: true },
  };
  const surface = new THREE.ShaderMaterial({
    uniforms, vertexShader,
    polygonOffset: true, polygonOffsetFactor: 1, polygonOffsetUnits: 1,
    fragmentShader: `
      varying vec3 p;
      varying vec3 n;
      uniform vec3 size, tint;
      uniform vec2 boss;
      uniform float hole;
      void main() {
        vec3 N = normalize(n);
        vec3 V = vec3(viewMatrix[0].z, viewMatrix[1].z, viewMatrix[2].z);
        vec3 L = normalize(vec3(-.65, -.55, 1.));
        vec3 R = reflect(-V, N);
        float light = .42 + .26 * N.z + .46 * max(dot(N,L), 0.) + .06 * dot(N,V);
        float rise = p.z - size.z * .5;
        float ao = 1.;
        if (boss.x > 0. && rise >= -.001) {
          float d = length(p.xy) - boss.x;
          float contact = max(0., d) + max(0., rise);
          ao -= .27 * exp(-contact * .82);
          // Soft penumbra on the top face opposite the key light.
          vec2 delta = p.xy - vec2(.32, .26) * min(boss.y, 16.);
          float blur = max(.5, boss.y * .48);
          float mask = smoothstep(boss.x - blur, boss.x + blur, length(delta));
          ao -= .22 * (1. - mask) * max(0., N.z) * (1. - step(.01, rise));
        }
        if (hole > 0.) {
          vec2 local = vec2(abs(p.x) - size.x * .25, p.y);
          float inside = 1. - smoothstep(hole, hole + 1.6, length(local));
          ao *= 1. - .62 * inside * (1. - exp(-abs(rise) * .45));
        }
        float radius = max(length(size.xy), 1.);
        float gradient = dot(p.xy / radius, vec2(-.8, .6));
        light += .24 * gradient + .16 * p.z / (size.z + boss.y);
        float spec = .32 * pow(max(0., dot(R, L)), 14.)
                   + .19 * pow(max(0., dot(R, normalize(vec3(.3, .85, .42)))), 9.)
                   + .055 * pow(1. - max(0., dot(V,N)), 3.);
        // Broad overhead reflection and a vertical softbox on curved walls.
        spec += .07 * pow(clamp(.55 + gradient, 0., 1.), 2.) * max(0., N.z);
        spec += .11 * pow(max(0., dot(N, normalize(vec3(.25, -.97, 0.)))), 45.);
        gl_FragColor = vec4((tint * light + spec) * ao, 1.);
        #include <colorspace_fragment>
      }`,
  });

  const floor = new THREE.ShaderMaterial({
    uniforms, vertexShader, transparent: true, depthWrite: false,
    fragmentShader: `
      varying vec3 p;
      uniform vec3 size;
      uniform bool grid, shadow;
      // Integrate subpixel lines and fade them at grazing angles.
      float lines(float stepSize) {
        vec2 q = p.xy / stepSize;
        vec2 footprint = max(fwidth(q), vec2(.00001));
        vec2 dist = abs(fract(q - .5) - .5) / footprint;
        return (1. - smoothstep(0., 1., min(dist.x, dist.y)))
             * (1. - smoothstep(.16, .55, max(footprint.x, footprint.y)));
      }
      void main() {
        float minor = lines(5.);
        float major = lines(25.);
        float fade = 1. - smoothstep(22., 110., length(p.xy) / max(length(size.xy)/72., 1.));
        float alpha = grid ? (.115 * minor + .07 * major) * fade : 0.;
        vec2 edge = max(abs(p.xy) - .5 * size.xy, 0.);
        float d = length(edge);
        if (shadow) {
          float extent = min(size.z / 10., 1.5);
          float soft = length(max(abs(p.xy - vec2(1.2,1.4)*extent) - .5 * size.xy, 0.));
          alpha += .24 * exp(-d * 1.2) + .16 * exp(-soft / (3.5 * extent));
        }
        gl_FragColor = vec4(.024, .048, .092, alpha);
        #include <colorspace_fragment>
      }`,
  });

  return {
    surface, floor, uniforms,
    resize([x, y, z, hole, , r, h]) {
      uniforms.size.value.set(x, y, z);
      uniforms.hole.value = hole;
      uniforms.boss.value.set(h ? r : 0, r ? h : 0);
    },
  };
}
