// One instanced quad per shape or glyph. Pixels in, premultiplied colour out.
struct UI { rect: vec4<f32>, uv: vec4<f32>, c0: vec4<f32>, c1: vec4<f32>, par: vec4<f32>, clip: vec4<f32> };
struct UF { res: vec4<f32> };
@group(0) @binding(0) var<uniform> U: UF;
@group(0) @binding(1) var<storage, read> q: array<UI>;
@group(0) @binding(2) var atlas: texture_2d<f32>;
@group(0) @binding(3) var us: sampler;
struct O { @builtin(position) pos: vec4<f32>, @location(0) p: vec2<f32>, @location(1) uv: vec2<f32>, @location(2) @interpolate(flat) i: u32, @location(3) t: vec2<f32> };
@vertex fn vs_ui(@builtin(vertex_index) vi: u32, @builtin(instance_index) ii: u32) -> O {
  let c = array<vec2<f32>, 6>(vec2(0.0, 0.0), vec2(1.0, 0.0), vec2(1.0, 1.0), vec2(0.0, 0.0), vec2(1.0, 1.0), vec2(0.0, 1.0))[vi];
  let e = q[ii]; var o: O; o.i = ii; let k = i32(e.par.x + 0.5); var p: vec2<f32>;
  if (k == 2) { // line from uv.xy to uv.zw, rect.x wide
    let a = e.uv.xy; let b = e.uv.zw; let d = normalize(b - a + 0.0001); let n = vec2(-d.y, d.x); let w = e.rect.x * 0.5 + 1.5;
    p = mix(a - d * w, b + d * w, c.x) + n * (c.y * 2.0 - 1.0) * w;
  } else if (k == 5) { // triangle or quad with corners rect.xy rect.zw uv.xy uv.zw
    p = array<vec2<f32>, 6>(e.rect.xy, e.rect.zw, e.uv.xy, e.rect.xy, e.uv.xy, e.uv.zw)[vi];
  } else { let g = select(0.0, e.par.w + 1.0, k != 1); p = e.rect.xy - g + c * (e.rect.zw + 2.0 * g); }
  o.p = p; o.t = c; o.uv = mix(e.uv.xy, e.uv.zw, c); o.pos = vec4(p.x * U.res.z * 2.0 - 1.0, 1.0 - p.y * U.res.w * 2.0, 0.0, 1.0); return o;
}
fn box(p: vec2<f32>, b: vec2<f32>, r: f32) -> f32 { let d = abs(p) - b + r; return length(max(d, vec2(0.0))) + min(max(d.x, d.y), 0.0) - r; }
@fragment fn fs_ui(v: O) -> @location(0) vec4<f32> {
  let e = q[v.i]; let k = i32(e.par.x + 0.5); var c = mix(e.c0, e.c1, v.t.y); var a = c.a;
  let s = textureSampleLevel(atlas, us, v.uv, 0.0).r;
  if (e.clip.z > 0.0 && (v.p.x < e.clip.x || v.p.y < e.clip.y || v.p.x > e.clip.x + e.clip.z || v.p.y > e.clip.y + e.clip.w)) { discard; }
  if (k == 0) { // rounded box: par.y radius, par.z border width (c1 is then the border colour), par.w shadow softness
    let h = e.rect.zw * 0.5; let d = box(v.p - e.rect.xy - h, h, e.par.y);
    if (e.par.w > 0.0) { a = e.c0.a * smoothstep(e.par.w, -e.par.w, d); c = e.c0; }
    else if (e.par.z > 0.0) { let ed = smoothstep(-e.par.z - 0.6, -e.par.z + 0.4, d); c = mix(e.c0, e.c1, ed); a = c.a * clamp(0.5 - d, 0.0, 1.0); }
    else { a *= clamp(0.5 - d, 0.0, 1.0); }
  } else if (k == 1) { // glyph: par.y pixels per sdf unit, par.z outline width, c1 outline colour
    let d = (s - 0.5) * e.par.y; let f = clamp(d + 0.5, 0.0, 1.0); c = e.c0; a = c.a * f;
    if (e.par.z > 0.0) { let o = clamp(d + e.par.z + 0.5, 0.0, 1.0) * e.c1.a; let oa = a + o * (1.0 - a); return vec4((c.rgb * a + e.c1.rgb * o * (1.0 - a)), oa); }
  } else if (k == 2) { let a0 = e.uv.xy; let ba = e.uv.zw - a0; let pa = v.p - a0; let h = clamp(dot(pa, ba) / max(dot(ba, ba), 0.0001), 0.0, 1.0); c = mix(e.c0, e.c1, h); a = c.a * clamp(e.rect.x * 0.5 - length(pa - ba * h) + 0.5, 0.0, 1.0); }
  else if (k == 3) { // ring or pie: par.y inner radius ratio, par.z fraction filled
    let h = e.rect.zw * 0.5; let d = v.p - e.rect.xy - h; let r = length(d); let g = fract(atan2(d.x, -d.y) / 6.28318 + 1.0); a *= clamp(h.x - r + 0.5, 0.0, 1.0) * clamp(r - h.x * e.par.y + 0.5, 0.0, 1.0); if (g > e.par.z) { discard; } }
  else if (k == 4) { // brushed panel: dark wood and iron grain
    let h = e.rect.zw * 0.5; let lp = v.p - e.rect.xy; let d = box(lp - h, h, e.par.y); let n = fract(sin(dot(floor(vec2(lp.x * 0.11, lp.y * 1.3)), vec2(12.9898, 78.233))) * 43758.5453); c = vec4(c.rgb * (0.93 + 0.14 * n), c.a); a = c.a * clamp(0.5 - d, 0.0, 1.0); }
  return vec4(c.rgb * a, a);
}
