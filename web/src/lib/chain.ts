// The hero's glass chain, its shape and its turn, in one place: the hero draws it (components/VeyaHero.tsx), and
// the opening (components/Intro.tsx) lands its dots on it, so both have to agree exactly.

export const NL = 7; // links in the shader; three to five are in the frame
export const LE = 0.29, R1 = 0.24, R2 = 0.09; // a link: half its straight run, its bend, its tube (half the frame's height = 1)
export const LOOP = 6.4, RUN = 4.6, T0 = 2.3; // one pass of the glare, its rest, and where the first frame is (overhead)
/** How fast the chain rolls about its own axis, radians a second (at pace 1), and where it starts. */
export const rollAt = (T: number) => 0.5 + T * 0.24;

/** The chain's light, along it: orange where it enters, through red and pink to blue and teal where it leaves (GLSL). */
export const PAL = `vec3 pal(float u){
  u=clamp(u,0.,1.);
  vec3 a=vec3(1.,.42,.14),b=vec3(1.,.2,.2),c=vec3(.92,.1,.38),d=vec3(.25,.28,1.),e=vec3(.12,.66,.68);
  return u<.3?mix(a,b,u/.3):u<.5?mix(b,c,(u-.3)/.2):u<.7?mix(c,d,(u-.5)/.2):mix(d,e,clamp((u-.7)/.24,0.,1.));
}`;

export type Arc = { cx: number; cy: number; R: number; s: number; a0: number; a1: number; first: number; tilt: number };
/** Where the chain hangs for a frame of this shape. Units: half the height = 1, y up. */
export const arcFor = (asp: number): Arc =>
  asp >= 1.05
    ? { cx: 0.3, cy: -0.77, R: 1.6, s: 1, a0: -1.75, a1: 0.98, first: -1.72, tilt: 0.2 }
    : { cx: 0.1, cy: -0.2, R: 0.8, s: 0.43, a0: -1.1, a1: 1.0, first: -1.22, tilt: 0.16 };

/** The links' places and turns for one frame: `roll` about the chain's own axis, `lean` from the pointer (-1…1). */
export function pose(L: Arc, roll: number, lx: number, ly: number, C: Float32Array, M: Float32Array) {
  const pitch = 2 * (LE + R1 - R2) * 0.93 * L.s;
  const dA = 2 * Math.asin(pitch / (2 * L.R));
  const ax = L.tilt + ly * 0.12, ay = lx * 0.16;
  const cxr = Math.cos(ax), sxr = Math.sin(ax), cyr = Math.cos(ay), syr = Math.sin(ay);
  const px = L.cx, py = L.cy + L.R * 0.55;
  const rot = (x: number, y: number, z: number): [number, number, number] => {
    const y1 = y * cxr - z * sxr, z1 = y * sxr + z * cxr;
    return [x * cyr + z1 * syr, y1, -x * syr + z1 * cyr];
  };
  for (let i = 0; i < NL; i++) {
    const a = L.first + i * dA, sa = Math.sin(a), ca = Math.cos(a);
    const ph = roll + i * Math.PI * 0.5, cp = Math.cos(ph), sp = Math.sin(ph);
    const X = rot(cp * sa, cp * ca, sp), Y = rot(ca, -sa, 0), Z = rot(-sp * sa, -sp * ca, cp);
    const c = rot(L.cx + L.R * sa - px, L.cy + L.R * ca - py, 0);
    C[i * 3] = c[0] + px; C[i * 3 + 1] = c[1] + py; C[i * 3 + 2] = c[2];
    const o = i * 9;
    M[o] = X[0]; M[o + 1] = Y[0]; M[o + 2] = Z[0]; M[o + 3] = X[1]; M[o + 4] = Y[1]; M[o + 5] = Z[1]; M[o + 6] = X[2]; M[o + 7] = Y[2]; M[o + 8] = Z[2];
  }
}
