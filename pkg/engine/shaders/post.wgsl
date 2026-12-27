struct PP { a: vec4<f32>, b: vec4<f32> };
@group(1) @binding(0) var<uniform> P: PP;
@group(2) @binding(0) var ps: sampler;
@group(2) @binding(1) var t0: texture_2d<f32>;
@group(2) @binding(2) var t1: texture_2d<f32>;
@group(2) @binding(3) var t2: texture_2d<f32>;
@group(2) @binding(4) var t3: texture_2d<f32>;
struct Q { @builtin(position) pos: vec4<f32>, @location(0) uv: vec2<f32> };
@vertex fn vs_full(@builtin(vertex_index) vi: u32) -> Q {
  let p = vec2(f32((vi << 1u) & 2u), f32(vi & 2u)); var o: Q; o.pos = vec4(p * 2.0 - 1.0, 0.0, 1.0); o.uv = vec2(p.x, 1.0 - p.y); return o;
}
fn wpos(uv: vec2<f32>, z: f32) -> vec3<f32> { let q = vec2(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0); return (F.fwd.xyz + F.right.xyz * q.x * F.right.w + F.up.xyz * q.y * F.up.w) * z; }
// ---- ambient occlusion from linear depth
@fragment fn fs_ao(v: Q) -> @location(0) vec4<f32> {
  let z = textureSampleLevel(t0, ps, v.uv, 0.0).x; if (z > 90.0) { return vec4(1.0); }
  let px = P.a.xy; let p = wpos(v.uv, z);
  let zx = textureSampleLevel(t0, ps, v.uv + vec2(px.x, 0.0), 0.0).x; let zxn = textureSampleLevel(t0, ps, v.uv - vec2(px.x, 0.0), 0.0).x;
  let zy = textureSampleLevel(t0, ps, v.uv + vec2(0.0, px.y), 0.0).x; let zyn = textureSampleLevel(t0, ps, v.uv - vec2(0.0, px.y), 0.0).x;
  let dx = select(p - wpos(v.uv - vec2(px.x, 0.0), zxn), wpos(v.uv + vec2(px.x, 0.0), zx) - p, abs(zx - z) < abs(zxn - z));
  let dy = select(p - wpos(v.uv - vec2(0.0, px.y), zyn), wpos(v.uv + vec2(0.0, px.y), zy) - p, abs(zy - z) < abs(zyn - z));
  let n = normalize(cross(dy, dx));
  let rad = 0.9; let sr = clamp(rad / (z * F.up.w * 2.0), 0.004, 0.12); var occ = 0.0;
  let r0 = fract(52.9829189 * fract(dot(v.pos.xy, vec2(0.06711056, 0.00583715)))) * 6.2832;
  for (var i = 0; i < 10; i++) {
    let f = (f32(i) + 0.5) / 10.0; let a = r0 + f32(i) * 2.399963; let o = vec2(cos(a) * F.up.w / F.right.w, sin(a)) * sr * sqrt(f);
    let q = v.uv + o; let d = wpos(q, textureSampleLevel(t0, ps, q, 0.0).x) - p; let l2 = dot(d, d);
    occ += max(dot(d, n) - 0.03 - z * 0.0015, 0.0) / (l2 + 0.05) * smoothstep(rad * rad * 1.6, 0.0, l2);
  }
  return vec4(clamp(1.0 - occ * 0.16, 0.0, 1.0));
}
@fragment fn fs_aoblur(v: Q) -> @location(0) vec4<f32> {
  let z = textureSampleLevel(t1, ps, v.uv, 0.0).x; var s = 0.0; var w = 0.0;
  for (var y = -1; y <= 2; y++) { for (var x = -1; x <= 2; x++) { let q = v.uv + (vec2(f32(x), f32(y)) - 0.5) * P.a.xy; let k = exp(-abs(textureSampleLevel(t1, ps, q, 0.0).x - z) * 3.0); s += textureSampleLevel(t0, ps, q, 0.0).x * k; w += k; } }
  return vec4(s / max(w, 0.001));
}
// ---- bloom
@fragment fn fs_down(v: Q) -> @location(0) vec4<f32> {
  let p = P.a.xy; var c = textureSampleLevel(t0, ps, v.uv, 0.0).rgb * 4.0;
  c += textureSampleLevel(t0, ps, v.uv + p * vec2(-1.0, -1.0), 0.0).rgb + textureSampleLevel(t0, ps, v.uv + p * vec2(1.0, -1.0), 0.0).rgb + textureSampleLevel(t0, ps, v.uv + p * vec2(-1.0, 1.0), 0.0).rgb + textureSampleLevel(t0, ps, v.uv + p, 0.0).rgb;
  c /= 8.0; if (P.a.z > 0.0) { c = min(c, vec3(24.0)); let l = max(max(c.r, c.g), c.b); c *= max(l - P.a.z, 0.0) / max(l, 0.0001); }
  return vec4(c, 1.0);
}
@fragment fn fs_up(v: Q) -> @location(0) vec4<f32> {
  let p = P.a.xy; var c = vec3(0.0);
  for (var i = 0; i < 8; i++) { let a = f32(i) * 0.7854; let k = select(1.0, 2.0, i % 2 == 1); c += textureSampleLevel(t0, ps, v.uv + vec2(cos(a), sin(a)) * p * select(2.0, 1.4, i % 2 == 1), 0.0).rgb * k; }
  return vec4(c / 12.0, 1.0);
}
// ---- light shafts: smear the sky glow away from the sun
@fragment fn fs_shaft(v: Q) -> @location(0) vec4<f32> {
  let s = P.a.xy; if (P.a.z <= 0.0) { return vec4(0.0); }
  var q = v.uv; let st = (s - v.uv) / 28.0; q += st * fract(52.98 * fract(dot(v.pos.xy, vec2(0.0671, 0.00584)))); var a = 0.0; var w = 1.0;
  for (var i = 0; i < 28; i++) { let z = textureSampleLevel(t0, ps, q, 0.0).x; a += step(140.0, z) * w; w *= 0.95; q += st; }
  let d = length((v.uv - s) * vec2(F.right.w / F.up.w, 1.0));
  return vec4(F.suncol.rgb * a / 15.0 * exp(-d * 2.2) * P.a.z, 1.0);
}
// ---- final picture
fn aces(x: vec3<f32>) -> vec3<f32> { return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), vec3(0.0), vec3(1.0)); }
fn enc(c: vec3<f32>) -> vec3<f32> { return select(1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, c * 12.92, c < vec3(0.0031308)); }
@fragment fn fs_comp(v: Q) -> @location(0) vec4<f32> {
  var uv = v.uv; let asp = vec2(F.right.w / F.up.w, 1.0);
  for (var i = 0; i < 8; i++) {
    let k = F.shockp[i]; if (k.y <= 0.0) { continue; }
    let c = F.vp * vec4(F.shock[i].xyz, 1.0); if (c.w < 0.3) { continue; }
    let sc = c.xy / c.w * vec2(0.5, -0.5) + 0.5; let r = F.shock[i].w / (c.w * F.up.w * 2.0); let w = max(k.x / (c.w * F.up.w * 2.0), 0.008);
    let d = (v.uv - sc) * asp * vec2(1.0, 1.7); let l = length(d); let f = exp(-pow((l - r) / w, 2.0)); uv -= d / max(l, 0.001) / asp * f * k.y;
  }
  let off = (uv - 0.5) * F.hurt.w * 0.012; var c = textureSampleLevel(t0, ps, uv, 0.0).rgb;
  if (F.hurt.w > 0.001) { c.r = textureSampleLevel(t0, ps, uv + off, 0.0).r; c.b = textureSampleLevel(t0, ps, uv - off, 0.0).b; }
  c *= mix(1.0, textureSampleLevel(t2, ps, uv, 0.0).x, F.misc.x);
  c += textureSampleLevel(t3, ps, uv, 0.0).rgb * F.misc.y;
  c = mix(c, textureSampleLevel(t1, ps, uv, 0.0).rgb, 0.0) + textureSampleLevel(t1, ps, uv, 0.0).rgb * F.post.y;
  c *= F.post.x * F.tint.rgb;
  let r = length((v.uv - 0.5) * vec2(1.15, 1.0)); c *= 1.0 - F.post.z * smoothstep(0.35, 0.95, r);
  c = aces(c); let l = dot(c, vec3(0.2126, 0.7152, 0.0722)); c = mix(vec3(l), c, F.post.w * (1.0 - F.hurt.z));
  c = enc(clamp(c, vec3(0.0), vec3(1.0))); c = mix(vec3(0.5), c, F.tint.a);
  let edge = smoothstep(0.3, 0.85, r + 0.06 * vnoise(v.uv * 9.0)); c = mix(c, vec3(0.45, 0.0, 0.02), edge * F.hurt.x); c = mix(c, vec3(1.0, 0.98, 0.94), F.hurt.y);
  c += (hash21(v.pos.xy + fract(F.eye.w) * 61.0) - 0.5) / 128.0;
  return vec4(clamp(c, vec3(0.0), vec3(1.0)), dot(c, vec3(0.299, 0.587, 0.114)));
}
@fragment fn fs_final(v: Q) -> @location(0) vec4<f32> {
  let m = textureSampleLevel(t0, ps, v.uv, 0.0); let p = P.a.xy; if (F.misc.z < 0.5) { return vec4(m.rgb, 1.0); }
  let nw = textureSampleLevel(t0, ps, v.uv + vec2(-1.0, -1.0) * p, 0.0).a; let ne = textureSampleLevel(t0, ps, v.uv + vec2(1.0, -1.0) * p, 0.0).a;
  let sw = textureSampleLevel(t0, ps, v.uv + vec2(-1.0, 1.0) * p, 0.0).a; let se = textureSampleLevel(t0, ps, v.uv + vec2(1.0, 1.0) * p, 0.0).a;
  let mn = min(m.a, min(min(nw, ne), min(sw, se))); let mx = max(m.a, max(max(nw, ne), max(sw, se))); if (mx - mn < max(0.04, mx * 0.1)) { return vec4(m.rgb, 1.0); }
  var d = vec2(-((nw + ne) - (sw + se)), (nw + sw) - (ne + se)); let rd = max((nw + ne + sw + se) * 0.03, 0.008); d = clamp(d / (min(abs(d.x), abs(d.y)) + rd), vec2(-8.0), vec2(8.0)) * p;
  let a = 0.5 * (textureSampleLevel(t0, ps, v.uv + d * -0.1667, 0.0).rgb + textureSampleLevel(t0, ps, v.uv + d * 0.1667, 0.0).rgb);
  let b = a * 0.5 + 0.25 * (textureSampleLevel(t0, ps, v.uv + d * -0.5, 0.0).rgb + textureSampleLevel(t0, ps, v.uv + d * 0.5, 0.0).rgb); let lb = dot(b, vec3(0.299, 0.587, 0.114));
  return vec4(select(b, a, lb < mn || lb > mx), 1.0);
}
