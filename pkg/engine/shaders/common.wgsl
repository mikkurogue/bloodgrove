// Shared by every scene pass. The Frame layout mirrors game/render/frame_uniforms in Blood.
struct Frame {
  vp: mat4x4<f32>,
  csm: array<mat4x4<f32>, 3>,
  eye: vec4<f32>,       // xyz, time
  right: vec4<f32>,     // xyz, tan(half fov) * aspect
  up: vec4<f32>,        // xyz, tan(half fov)
  fwd: vec4<f32>,       // xyz, near
  sun: vec4<f32>,       // direction to the light, intensity
  suncol: vec4<f32>,    // rgb, disc size
  skytop: vec4<f32>,    // rgb, stars
  skyhor: vec4<f32>,    // rgb, clouds
  amb_up: vec4<f32>,    // rgb, aurora
  amb_dn: vec4<f32>,    // rgb, blood moon
  fog: vec4<f32>,       // rgb, density
  fog2: vec4<f32>,      // height falloff, base height, start, sun scatter
  split: vec4<f32>,     // cascade far distances, shadow strength
  res: vec4<f32>,       // render width, height, 1/w, 1/h
  hero: vec4<f32>,      // xyz, ground bend radius
  wind: vec4<f32>,      // direction xz, strength, gust
  world: vec4<f32>,     // half extent, cell size, grid count, mask half extent
  gcol0: vec4<f32>,     // grass a, density
  gcol1: vec4<f32>,     // grass b, blade height
  gcol2: vec4<f32>,     // dirt, wetness
  gcol3: vec4<f32>,     // rock, snow cover
  gcol4: vec4<f32>,     // cover colour (snow, ash, moss), emissive cracks
  post: vec4<f32>,      // exposure, bloom, vignette, saturation
  tint: vec4<f32>,      // rgb grade, contrast
  hurt: vec4<f32>,      // hurt, white flash, desaturate, aberration
  weather: vec4<f32>,   // kind, amount, speed, size
  lgrid: vec4<f32>,     // light grid origin xz, cell size, cells per side
  misc: vec4<f32>,      // ao strength, shafts, fxaa, render scale
  shock: array<vec4<f32>, 8>, // xyz, radius
  shockp: array<vec4<f32>, 8>, // width, strength
  bend: array<vec4<f32>, 16>, // xyz, radius of things pressing the grass down
};
struct Inst { a: vec4<f32>, b: vec4<f32>, c: vec4<f32>, col: vec4<f32>, par: vec4<f32> };
struct View { vp: mat4x4<f32> };

@group(0) @binding(0) var<uniform> F: Frame;
@group(0) @binding(1) var<storage, read> insts: array<Inst>;
@group(0) @binding(2) var<storage, read> lights: array<vec4<f32>>;
@group(0) @binding(3) var<storage, read> lgrid: array<u32>;
@group(0) @binding(4) var heights: texture_2d<f32>;
@group(0) @binding(5) var maskt: texture_2d<f32>;
@group(0) @binding(6) var samp: sampler;
@group(0) @binding(7) var shadowt: texture_depth_2d_array;
@group(0) @binding(8) var shsamp: sampler_comparison;
@group(0) @binding(9) var<storage, read> parts: array<vec4<f32>>;
@group(0) @binding(10) var<storage, read> decals: array<vec4<f32>>;
@group(1) @binding(0) var<uniform> V: View;

fn hash11(p0: f32) -> f32 { var p = fract(p0 * 0.1031); p *= p + 33.33; p *= p + p; return fract(p); }
fn hash21(p: vec2<f32>) -> f32 { var q = fract(vec3<f32>(p.xyx) * 0.1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
fn hash22(p: vec2<f32>) -> vec2<f32> { var q = fract(vec3<f32>(p.xyx) * vec3<f32>(0.1031, 0.1030, 0.0973)); q += dot(q, q.yzx + 33.33); return fract((q.xx + q.yz) * q.zy); }
fn vnoise(p: vec2<f32>) -> f32 {
  let i = floor(p); let f = fract(p); let u = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x), mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x), u.y);
}
fn fbm(p0: vec2<f32>) -> f32 {
  var p = p0; var a = 0.5; var s = 0.0;
  for (var i = 0; i < 4; i++) { s += a * vnoise(p); p = mat2x2<f32>(1.6, 1.2, -1.2, 1.6) * p; a *= 0.5; }
  return s;
}

// Ground height, using the same triangles the simulation walks on.
fn height(p: vec2<f32>) -> f32 {
  let n = i32(F.world.z);
  let q = clamp((p + F.world.x) / F.world.y, vec2(0.0), vec2(F.world.z - 1.001));
  let i = vec2<i32>(q); let f = q - floor(q);
  let h00 = textureLoad(heights, i, 0).x;
  let h10 = textureLoad(heights, vec2(min(i.x + 1, n - 1), i.y), 0).x;
  let h01 = textureLoad(heights, vec2(i.x, min(i.y + 1, n - 1)), 0).x;
  let h11 = textureLoad(heights, vec2(min(i.x + 1, n - 1), min(i.y + 1, n - 1)), 0).x;
  if (f.x >= f.y) { return h00 + f.x * (h10 - h00) + f.y * (h11 - h10); }
  return h00 + f.y * (h01 - h00) + f.x * (h11 - h01);
}
// ---- the sea: the same sum of waves the simulation floats on -------------------------------------------
// shockp[0].zw swell, whirlpools; shockp[1..2].zw where they are; shockp[3].zw and shockp[4].z colour; shockp[4].w time
const WV = array<vec4<f32>, 4>(vec4(0.8, 0.6, 0.118, 1.02), vec4(0.95, -0.31, 0.207, 1.36), vec4(0.24, 0.97, 0.36, 1.82), vec4(-0.7, 0.71, 0.63, 2.4));
const WA = array<f32, 4>(1.0, 0.5, 0.22, 0.09);
fn at_sea() -> bool { return F.shockp[0].z > 0.0; }
// height, and how it leans along x and z
fn wave(p: vec2<f32>, floor_y: f32) -> vec3<f32> {
  var h = vec3(0.0);
  for (var i = 0; i < 4; i++) { let w = WV[i]; let a = dot(w.xy, p) * w.z - F.shockp[4].w * w.w; let c = cos(a) * w.z * WA[i]; h += vec3(sin(a) * WA[i], c * w.x, c * w.y); }
  h *= F.shockp[0].z * (0.12 + 0.88 * smoothstep(-0.3, 7.0, -floor_y));
  for (var i = 0; i < i32(F.shockp[0].w); i++) { let d = p - F.shockp[i + 1].zw; let e = 5.5 * exp(-dot(d, d) / 70.0); h += vec3(-e, d * e * 2.0 / 70.0); }
  return h;
}
fn ground_n(p: vec2<f32>) -> vec3<f32> {
  let e = 0.7;
  return normalize(vec3(height(p - vec2(e, 0.0)) - height(p + vec2(e, 0.0)), 2.0 * e, height(p - vec2(0.0, e)) - height(p + vec2(0.0, e))));
}
// Whatever is on top: the ground, or the water over it.
fn top(p: vec2<f32>) -> f32 { let g = height(p); if (!at_sea()) { return g; } return max(g, wave(p, g).x); }
// r blood, g burn, b cut or trampled, a frost
fn mask(p: vec2<f32>) -> vec4<f32> { return textureSampleLevel(maskt, samp, p / (2.0 * F.world.w) + 0.5, 0.0); }

fn ground_albedo(p: vec2<f32>, n: vec3<f32>, h: f32, m: vec4<f32>, facet: f32) -> vec3<f32> {
  let big = fbm(p * 0.045);
  let small = vnoise(p * 0.7);
  var c = mix(F.gcol0.rgb, F.gcol1.rgb, smoothstep(0.32, 0.62, big + (small - 0.5) * 0.22));
  c *= 0.88 + 0.24 * facet;
  let dirt = smoothstep(0.6, 0.72, fbm(p * 0.09 + 17.0) + (small - 0.5) * 0.12);
  c = mix(c, F.gcol2.rgb * (0.85 + 0.3 * small), dirt * 0.85);
  let steep = smoothstep(0.86, 0.72, n.y + (small - 0.5) * 0.08);
  let strata = 0.82 + 0.3 * vnoise(vec2(h * 1.6 + big * 3.0, 3.0));
  c = mix(c, F.gcol3.rgb * strata * (0.9 + 0.2 * facet), steep);
  let cover = F.gcol3.a * smoothstep(0.74, 0.9, n.y + (big - 0.5) * 0.35) * smoothstep(0.25, 0.5, big + F.gcol3.a * 0.5);
  c = mix(c, F.gcol4.rgb * (0.94 + 0.1 * facet), cover);
  c = mix(c, vec3(0.86, 0.93, 1.0) * 0.8, m.a * 0.75);
  c = mix(c, c * 0.3 + vec3(0.02, 0.016, 0.014), m.g * 0.8);
  if (at_sea()) { c = mix(c, vec3(0.27, 0.225, 0.155) * (0.86 + 0.28 * small) * (1.0 - 0.45 * smoothstep(0.5, -0.1, h)), smoothstep(1.35, 0.85, h + (small - 0.5) * 0.5)); }
  let bl = smoothstep(0.2, 0.42, m.r + (vnoise(p * 3.1) - 0.5) * 0.3 + (small - 0.5) * 0.12);
  c = mix(c, vec3(0.085, 0.003, 0.005) * (0.7 + 0.6 * small), bl * 0.88);
  return c;
}

fn shadow_at(wp: vec3<f32>, n: vec3<f32>) -> f32 {
  let d = dot(wp - F.eye.xyz, F.fwd.xyz);
  var c = 2;
  if (d < F.split.x) { c = 0; } else if (d < F.split.y) { c = 1; }
  if (d > F.split.z) { return 1.0; }
  let bias = array<f32, 3>(0.035, 0.08, 0.2);
  let q = F.csm[c] * vec4(wp + n * bias[c], 1.0);
  let uv = q.xy * vec2(0.5, -0.5) + 0.5;
  let t = 1.0 / f32(textureDimensions(shadowt).x);
  var s = 0.0;
  let o = array<vec2<f32>, 5>(vec2(0.0, 0.0), vec2(-0.9, -0.4), vec2(0.4, -0.9), vec2(0.9, 0.4), vec2(-0.4, 0.9));
  for (var i = 0; i < 5; i++) { s += textureSampleCompareLevel(shadowt, shsamp, uv + o[i] * t * 1.25, c, q.z); }
  let fade = smoothstep(F.split.z * 0.85, F.split.z, d);
  return mix(1.0, mix(s * 0.2, 1.0, fade), F.split.w);
}

fn point_lights(wp: vec3<f32>, n: vec3<f32>, wrap: f32) -> vec3<f32> {
  let q = (wp.xz - F.lgrid.xy) / F.lgrid.z;
  let m = i32(F.lgrid.w);
  let i = vec2<i32>(floor(q));
  if (i.x < 0 || i.y < 0 || i.x >= m || i.y >= m) { return vec3(0.0); }
  var s = vec3(0.0);
  let base = u32(i.y * m + i.x) * 8u;
  for (var k = 0u; k < 8u; k++) {
    let li = lgrid[base + k];
    if (li == 0xffffffffu) { break; }
    let l = lights[li * 2u]; let c = lights[li * 2u + 1u];
    let d = l.xyz - wp; let r2 = dot(d, d);
    let w = max(1.0 - r2 / (l.w * l.w), 0.0);
    let ndl = max((dot(n, d) / sqrt(r2 + 0.01) + wrap) / (1.0 + wrap), 0.0);
    s += c.rgb * (w * w * ndl / (1.0 + r2 * 0.35));
  }
  // Many lights on one spot pile up softly instead of burning out to white.
  return s / (1.0 + 0.32 * max(s.r, max(s.g, s.b)));
}

fn sky_color(d: vec3<f32>) -> vec3<f32> {
  let y = max(d.y, 0.0);
  var c = mix(F.skyhor.rgb, F.skytop.rgb, pow(smoothstep(-0.02, 0.75, y), 0.6));
  let s = max(dot(d, F.sun.xyz), 0.0);
  c += F.suncol.rgb * (pow(s, 6.0) * 0.12 + pow(s, 48.0) * 0.3) * F.fog2.w;
  return c;
}
fn fog_apply(c: vec3<f32>, wp: vec3<f32>) -> vec3<f32> {
  let v = wp - F.eye.xyz; let d = length(v); let dir = v / max(d, 0.001);
  let k = F.fog2.x;
  let h0 = exp(-max(F.eye.y - F.fog2.y, -4.0) * k);
  let t = max(abs(dir.y) * k * d, 0.0001) * sign(dir.y + 0.00001);
  let od = F.fog.a * h0 * max(d - F.fog2.z, 0.0) * clamp((1.0 - exp(-t)) / t, 0.0, 6.0);
  let f = 1.0 - exp(-od);
  let s = max(dot(dir, F.sun.xyz), 0.0);
  let fc = F.fog.rgb + F.suncol.rgb * F.fog2.w * (pow(s, 5.0) * 0.35 + pow(s, 24.0) * 0.35);
  return mix(c, fc, min(f, 0.97));
}

struct Surf { alb: vec3<f32>, n: vec3<f32>, spec: f32, rim: f32, trans: f32 };
fn shade(s: Surf, wp: vec3<f32>) -> vec3<f32> {
  let v = normalize(F.eye.xyz - wp);
  let sh = shadow_at(wp, s.n);
  let l0 = dot(s.n, F.sun.xyz);
  // A soft two-step ramp keeps the painted low poly look.
  let ramp = mix(smoothstep(-0.12, 0.9, l0), smoothstep(0.0, 0.28, l0) * 0.42 + smoothstep(0.45, 0.68, l0) * 0.58, 0.5);
  let sunl = F.suncol.rgb * F.sun.w * sh;
  var li = sunl * ramp + mix(F.amb_dn.rgb, F.amb_up.rgb, s.n.y * 0.5 + 0.5);
  li += sunl * s.trans * max(dot(-v, F.sun.xyz) * 0.5 + 0.5, 0.0) * 0.6;
  li += point_lights(wp, s.n, 0.35);
  var c = s.alb * li;
  let h = normalize(F.sun.xyz + v);
  c += sunl * s.spec * pow(max(dot(s.n, h), 0.0), 40.0) * step(0.0, l0);
  let fr = pow(clamp(1.0 - dot(s.n, v), 0.0, 1.0), 3.0);
  c += (F.amb_up.rgb * 0.9 + sunl * 0.35) * fr * s.rim;
  return c;
}
