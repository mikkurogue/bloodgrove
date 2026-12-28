struct VO {
  @builtin(position) pos: vec4<f32>,
  @location(0) wp: vec3<f32>,
  @location(1) nrm: vec3<f32>,
  @location(2) col: vec4<f32>,
  @location(3) @interpolate(flat) par: vec4<f32>,
  @location(4) @interpolate(flat) id: f32,
  @location(5) lp: vec3<f32>,
};

// ---- instanced unit meshes -----------------------------------------------------------------
// par: emit, flash, taper, material (0 matte, 1 metal, 2 foliage, 3 ice, 4 spirit, 5 skin, 6 water)
fn inst_pos(i: Inst, lp0: vec3<f32>) -> vec3<f32> {
  var lp = lp0;
  if (i.par.z != 0.0) { let k = mix(1.0, i.par.z, lp.y * 0.5 + 0.5); lp = vec3(lp.x * k, lp.y, lp.z * k); }
  var w = i.a.xyz * lp.x + i.b.xyz * lp.y + i.c.xyz * lp.z + vec3(i.a.w, i.b.w, i.c.w);
  if (i.par.w == 2.0) {
    let g = height(w.xz); let hh = max(w.y - g, 0.0);
    let ph = F.eye.w * 1.7 + w.x * 0.23 + w.z * 0.19;
    let k = F.wind.z * hh * hh * 0.006;
    w.x += (F.wind.x * (0.7 + 0.5 * sin(ph)) + 0.35 * sin(ph * 2.3 + w.y)) * k;
    w.z += (F.wind.y * (0.7 + 0.5 * sin(ph)) + 0.35 * cos(ph * 2.1 + w.y)) * k;
  }
  if (i.par.w == 6.0) { w.y = wave(w.xz, height(w.xz)).x; }
  return w;
}
@vertex fn vs_inst(@location(0) p: vec3<f32>, @location(1) n: vec3<f32>, @location(2) aux: vec2<f32>, @builtin(instance_index) ii: u32) -> VO {
  let i = insts[ii];
  var o: VO;
  let w = inst_pos(i, p);
  o.wp = w; o.pos = V.vp * vec4(w, 1.0);
  // Cofactor normals survive any squash and stretch.
  let nn = cross(i.b.xyz, i.c.xyz) * n.x + cross(i.c.xyz, i.a.xyz) * n.y + cross(i.a.xyz, i.b.xyz) * n.z;
  o.nrm = nn * sign(dot(cross(i.b.xyz, i.c.xyz), i.a.xyz));
  o.col = vec4(i.col.rgb * mix(1.0, aux.x, 0.35), i.col.a); o.par = i.par; o.id = f32(ii % 97u) / 97.0; o.lp = p;
  if (aux.y > 0.0) {
    // A sculpted part brings its own colour and material; the row only tints it. Material 8 tints nothing but the paint.
    let q = u32(aux.y); let vm = q >> 21u; let vc = vec3(f32((q >> 14u) & 127u), f32((q >> 7u) & 127u), f32(q & 127u)) / 127.0;
    o.col = vec4(vc * vc * select(i.col.rgb, vec3(1.0), i.par.w == 8.0 && vm != 7u), i.col.a);
    if (i.par.w == 0.0 || i.par.w == 8.0) { o.par.w = 10.0 + f32(vm); }
  }
  return o;
}
@vertex fn vs_inst_shadow(@location(0) p: vec3<f32>, @location(1) n: vec3<f32>, @location(2) aux: vec2<f32>, @builtin(instance_index) ii: u32) -> @builtin(position) vec4<f32> {
  return V.vp * vec4(inst_pos(insts[ii], p), 1.0);
}
fn bayer(p: vec2<f32>) -> f32 { let q = vec2<u32>(p) % 4u; let m = array<f32, 16>(0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0); return (m[q.y * 4u + q.x] + 0.5) / 16.0; }
fn n3(p: vec3<f32>) -> f32 {
  let i = floor(p); let f = fract(p); let u = f * f * (3.0 - 2.0 * f); let k = i.z * 37.0;
  let a = i.xy + vec2(k, k * 0.71); let b = a + vec2(37.0, 26.27);
  let lo = mix(mix(hash21(a), hash21(a + vec2(1.0, 0.0)), u.x), mix(hash21(a + vec2(0.0, 1.0)), hash21(a + vec2(1.0, 1.0)), u.x), u.y);
  let hi = mix(mix(hash21(b), hash21(b + vec2(1.0, 0.0)), u.x), mix(hash21(b + vec2(0.0, 1.0)), hash21(b + vec2(1.0, 1.0)), u.x), u.y);
  return mix(lo, hi, u.z);
}
// How coarse the grain of each material is, and how deep.
const GRAIN = array<vec4<f32>, 8>(vec4(46.0, 46.0, 46.0, 0.006), vec4(16.0, 60.0, 16.0, 0.0025), vec4(24.0, 24.0, 24.0, 0.004), vec4(1.0, 1.0, 1.0, 0.0), vec4(7.0, 7.0, 7.0, 0.012), vec4(8.0, 8.0, 8.0, 0.035), vec4(44.0, 11.0, 44.0, 0.012), vec4(6.0, 30.0, 60.0, 0.005));
// Sculpted parts: 0 cloth and leather, 1 metal, 2 skin, 3 light, 4 ice, 5 stone, 6 fur, 7 paint.
fn sculpted(v: VO, m: i32, sn: vec3<f32>, grain: f32, eyev: vec3<f32>) -> vec3<f32> {
  if (m == 3) { return v.col.rgb * (1.5 + 0.5 * max(dot(sn, eyev), 0.0)); }
  var s: Surf; s.alb = v.col.rgb * 0.62; s.spec = 0.03; s.rim = 0.16; s.trans = 0.0;
  s.n = sn; s.alb *= 0.78 + 0.44 * grain;
  if (m == 1) { s.alb *= 0.6; s.rim = 0.12; } else if (m == 2) { s.spec = 0.1; s.trans = 0.18; s.rim = 0.24; }
  else if (m == 4) { s.spec = 0.8; s.trans = 0.4; s.rim = 0.5; } else if (m == 6) { s.trans = 0.1; s.rim = 0.28; }
  var c = shade(s, v.wp);
  if (m == 1) {
    // Metal mirrors the sky above and the dark ground below.
    let r = reflect(-eyev, s.n); let sky = mix(F.amb_dn.rgb * 0.8, sky_color(r) * 1.15 + F.amb_up.rgb * 0.5, smoothstep(-0.25, 0.35, r.y));
    let h = normalize(F.sun.xyz + eyev); let gl = pow(max(dot(s.n, h), 0.0), 36.0) * smoothstep(0.0, 0.2, dot(s.n, F.sun.xyz));
    c += v.col.rgb * (sky * 0.7 + F.suncol.rgb * F.sun.w * gl * 0.7 + point_lights(v.wp, r, 0.1) * 0.35);
  }
  c = mix(c, v.col.rgb * 1.3 + vec3(0.25, 0.03, 0.01), clamp(v.par.x, 0.0, 1.0));
  let hit = clamp(v.par.y, 0.0, 1.0);
  return c + (vec3(0.5, 0.42, 0.34) * pow(max(1.0 - abs(dot(s.n, eyev)), 0.0), 2.0) + c * 0.35) * hit;
}
// The sea. Opaque, but it works out the bottom for itself, so the shallows are clear and the deep is not.
fn water(wp: vec3<f32>) -> vec3<f32> {
  let p = wp.xz; let t = F.shockp[4].w; let ev = F.eye.xyz - wp; let dist = length(ev); let v = ev / dist;
  let g = height(p); let w = wave(p, g); let depth = max(w.x - g, 0.0);
  let near = 1.0 / (1.0 + dist * 0.022);
  let q1 = p * 0.55 + vec2(t * 0.55, t * 0.3); let q2 = p * 1.7 - vec2(t * 0.4, t * 0.9); let e = 0.12;
  let r1 = vec2(vnoise(q1 + vec2(e, 0.0)) - vnoise(q1 - vec2(e, 0.0)), vnoise(q1 + vec2(0.0, e)) - vnoise(q1 - vec2(0.0, e))) / (2.0 * e);
  let r2 = vec2(vnoise(q2 + vec2(e, 0.0)) - vnoise(q2 - vec2(e, 0.0)), vnoise(q2 + vec2(0.0, e)) - vnoise(q2 - vec2(0.0, e))) / (2.0 * e);
  let n = normalize(vec3(-w.y - (r1.x * 0.13 + r2.x * 0.1) * near, 1.0, -w.z - (r1.y * 0.13 + r2.y * 0.1) * near));
  let sh = shadow_at(wp, vec3(0.0, 1.0, 0.0));
  let sun = F.suncol.rgb * F.sun.w; let l = max(dot(n, F.sun.xyz), 0.0);
  let lit = F.amb_up.rgb + sun * (0.25 + 0.4 * l) * mix(0.35, 1.0, sh);
  let deepc = vec3(F.shockp[3].zw, F.shockp[4].z);
  let crest = smoothstep(0.1, 1.5, w.x / max(F.shockp[0].z, 0.1));
  // Light comes through the tops of the waves when the sun is behind them.
  let through = pow(max(dot(-v, F.sun.xyz), 0.0), 2.0) * 0.7 + 0.25;
  var body = deepc * lit * (1.6 + 1.6 * vnoise(p * 0.03)) + deepc * vec3(0.9, 1.5, 1.25) * sun * crest * through * 0.9;
  let caustic = pow(vnoise(p * 1.1 + vec2(t * 0.5, sin(t * 0.4))) * vnoise(p * 1.4 - vec2(t * 0.35, t * 0.2)) * 2.2, 2.0);
  let sand = vec3(0.3, 0.26, 0.18) * lit * (0.75 + 0.7 * caustic * sh);
  body = mix(mix(sand, sand * vec3(0.3, 0.95, 0.9), clamp(depth * 0.45, 0.0, 1.0)), body, 1.0 - exp(-max(depth - 0.15, 0.0) * 0.42));
  let fr = 0.03 + 0.97 * pow(clamp(1.0 - max(dot(n, v), 0.0), 0.0, 1.0), 4.5);
  var r = reflect(-v, n); r.y = abs(r.y) + 0.03;
  let sky = mix(sky_color(normalize(r)), F.skyhor.rgb, F.skyhor.a * 0.35);
  var c = mix(body, min(sky, vec3(0.75)), min(fr, 0.72));
  let h = normalize(F.sun.xyz + v); let nh = max(dot(n, h), 0.0);
  c += sun * sh * (pow(nh, 420.0) * 1.1 + pow(nh, 70.0) * 0.03);
  c += point_lights(wp, n, 0.5) * (0.05 + deepc * 2.0);
  // Foam: along the shore, on the crests, behind the ship and round the whirlpools. Drawn as torn lace, never as fog.
  let lace = vnoise(p * 0.9 + r1 * 0.2) * 0.55 + vnoise(p * 2.3 - vec2(t * 0.25, 0.0)) * 0.3 + vnoise(p * 5.1 + vec2(0.0, t * 0.3)) * 0.15;
  var f = smoothstep(1.0, 0.0, depth / (0.75 + 0.35 * sin(t * 0.9 + p.x * 0.12 + p.y * 0.09))) * 0.8;
  f = max(f, smoothstep(1.3, 0.8, depth) * smoothstep(0.75, 1.0, sin(depth * 5.0 + t * 1.6)) * 0.62);
  f = max(f, smoothstep(0.85, 1.5, w.x / max(F.shockp[0].z, 0.1)) * smoothstep(0.48, 0.72, vnoise(p * 0.12 + t * 0.05)) * 0.55 * near);
  for (var k = 0; k < 15; k++) {
    let a = F.bend[k]; let b = F.bend[k + 1]; if (b.w <= 0.0) { break; }
    let ab = b.xz - a.xz; let u = clamp(dot(p - a.xz, ab) / max(dot(ab, ab), 0.01), 0.0, 1.0); let d = distance(p, a.xz + ab * u);
    let wd = mix(a.w, b.w, u); let age = (f32(k) + u) / 13.0; let s = mix(a.y, b.y, u);
    f = max(f, (smoothstep(wd * 0.35, 0.0, abs(d - wd)) * 0.75 + smoothstep(wd * 0.8, 0.0, d) * 0.48 * (1.0 - age)) * (1.0 - age * age) * s);
  }
  for (var i = 0; i < i32(F.shockp[0].w); i++) {
    let d = p - F.shockp[i + 1].zw; let m = length(d);
    if (m < 18.0) { let arm = sin(atan2(d.y, d.x) * 3.0 + m * 0.75 + t * 3.2 + 6.0 / (m * 0.2 + 0.6)); f = max(f, smoothstep(0.1, 0.95, arm) * smoothstep(18.0, 9.0, m) * 0.85); c *= mix(0.25, 1.0, smoothstep(0.0, 6.0, m)); }
  }
  let foam = smoothstep(1.0 - f, 1.0 - f + 0.16, lace + 0.12) * step(0.02, f);
  c = mix(c, vec3(0.78, 0.84, 0.86) * (F.amb_up.rgb * 1.3 + sun * 0.42 * mix(0.4, 1.0, sh) * (0.5 + 0.6 * l)), foam * 0.92);
  return c;
}
@fragment fn fs_inst(v: VO) -> @location(0) vec4<f32> {
  if (v.par.w == 6.0) { return vec4(fog_apply(water(v.wp), v.wp), 1.0); }
  let gr = GRAIN[clamp(i32(v.par.w + 0.5) - 10, 0, 7)];
  let near = clamp(1.4 - distance(F.eye.xyz, v.wp) / 20.0, 0.0, 1.0);
  var grain = 0.5;
  if (near > 0.0 && v.par.w > 9.5) { grain = n3(v.lp * gr.xyz) * 0.65 + n3(v.lp * gr.xyz * 2.3 + 7.0) * 0.35; }
  let wx = dpdx(v.wp); let wy = dpdy(v.wp); let hx = dpdx(grain) * gr.w; let hy = dpdy(grain) * gr.w;
  if (v.col.a < 0.999 && v.col.a < bayer(v.pos.xy)) { discard; }
  var sn = normalize(v.nrm);
  let eyev = normalize(F.eye.xyz - v.wp);
  if (dot(sn, eyev) < -0.35) { sn = -sn; }
  let mat = i32(v.par.w + 0.5);
  if (mat >= 10) {
    // Tilt the normal along the slope of the grain.
    let r1 = cross(wy, sn); let r2 = cross(sn, wx); let det = dot(wx, r1);
    sn = normalize(abs(det) * sn - sign(det) * (hx * r1 + hy * r2) * near);
    return vec4(fog_apply(sculpted(v, mat - 10, sn, mix(0.5, grain, near), eyev), v.wp), 1.0);
  }
  var s: Surf;
  s.n = sn;
  s.alb = v.col.rgb; s.spec = 0.0; s.rim = 0.35; s.trans = 0.0;
  if (mat == 1) { s.spec = 1.4; s.rim = 0.7; s.alb *= 0.85; }
  if (mat == 2) { s.trans = 0.55; s.alb *= 0.9 + 0.2 * v.id; s.rim = 0.15; }
  if (mat == 3) { s.spec = 1.0; s.rim = 1.3; s.trans = 0.5; }
  if (mat == 5) { s.rim = 0.55; }
  var c = shade(s, v.wp);
  if (mat == 4) {
    let fr = pow(max(1.0 - abs(dot(s.n, eyev)), 0.0), 1.6);
    c = v.col.rgb * (0.25 + 2.2 * fr) + v.col.rgb * 0.25;
  }
  // Lit things burn hot in the middle and hold their colour at the rim.
  let core = pow(abs(dot(sn, eyev)), 3.0) * clamp(v.par.x - 1.0, 0.0, 1.0);
  c = mix(c, v.col.rgb * (0.8 + 0.35 * max(v.par.x - 1.0, 0.0)) + vec3(0.9, 0.8, 0.7) * core, clamp(v.par.x, 0.0, 1.0));
  // A struck body lights up along its edge and keeps its shape and colour.
  let hit = clamp(v.par.y, 0.0, 1.0);
  c += (vec3(0.5, 0.42, 0.34) * pow(max(1.0 - abs(dot(s.n, eyev)), 0.0), 2.0) + c * 0.35) * hit;
  return vec4(fog_apply(c, v.wp), 1.0);
}

// ---- terrain -------------------------------------------------------------------------------
struct TO { @builtin(position) pos: vec4<f32>, @location(0) wp: vec3<f32>, @location(1) nrm: vec3<f32>, @location(2) @interpolate(flat) facet: f32 };
@vertex fn vs_terrain(@location(0) p: vec3<f32>, @location(1) n: vec3<f32>, @location(2) aux: vec2<f32>) -> TO {
  var o: TO; o.wp = p; o.pos = V.vp * vec4(p, 1.0); o.nrm = n; o.facet = aux.x; return o;
}
@vertex fn vs_terrain_shadow(@location(0) p: vec3<f32>) -> @builtin(position) vec4<f32> { return V.vp * vec4(p, 1.0); }
@fragment fn fs_terrain(v: TO) -> @location(0) vec4<f32> {
  let sn = normalize(v.nrm);
  let m = mask(v.wp.xz);
  var s: Surf;
  // Lumps and pebbles, felt by the light but not by the feet.
  let bump = vec2(vnoise(v.wp.xz * 1.3) + 0.5 * vnoise(v.wp.xz * 4.1), vnoise(v.wp.xz * 1.3 + 31.0) + 0.5 * vnoise(v.wp.xz * 4.1 + 17.0)) - 0.75;
  s.n = normalize(sn + vec3(bump.x, 0.0, bump.y) * 0.42);
  s.alb = ground_albedo(v.wp.xz, sn, v.wp.y, m, vnoise(v.wp.xz * 0.9 + 5.0));
  let wet = clamp(F.gcol2.a + smoothstep(0.25, 0.6, m.r) * 0.7, 0.0, 1.0);
  s.spec = wet * 0.5 + m.a * 0.4; s.rim = 0.08 + 0.3 * m.a; s.trans = 0.0;
  s.alb *= 1.0 - 0.3 * wet;
  var c = shade(s, v.wp);
  if (F.gcol4.a > 0.0) {
    // Cracks of fire (Muspelheim) or spirit light (Helheim).
    let q = v.wp.xz * 0.22; let w = q + vec2(fbm(q * 1.7), fbm(q * 1.7 + 9.0)) * 1.4;
    let r = abs(fbm(w) - 0.47);
    let pulse = 0.7 + 0.3 * sin(F.eye.w * 1.3 + v.wp.x * 0.3 + v.wp.z * 0.2);
    let crack = smoothstep(0.013, 0.0, r) * smoothstep(0.75, 0.95, sn.y);
    c = mix(c, vec3(0.01), smoothstep(0.04, 0.01, r) * 0.8 * smoothstep(0.75, 0.95, sn.y));
    c += F.gcol0.rgb * 0.0 + F.suncol.rgb * 0.0 + mix(vec3(3.2, 0.7, 0.09), vec3(0.1, 1.5, 0.75), step(1.5, F.gcol4.a)) * crack * pulse * fract(F.gcol4.a + 0.0001) * 2.0;
  }
  c += vec3(1.5, 0.26, 0.04) * smoothstep(0.78, 1.0, m.g) * smoothstep(0.7, 0.95, vnoise(v.wp.xz * 7.0 + F.eye.w * 0.25)) * 0.22;
  return vec4(fog_apply(c, v.wp), 1.0);
}

// ---- grass: every blade is computed from its index ------------------------------------------
struct GO { @builtin(position) pos: vec4<f32>, @location(0) wp: vec3<f32>, @location(1) n: vec3<f32>, @location(2) col: vec3<f32>, @location(3) t: f32 };
fn blade(vi: u32, ii: u32, side: u32, cell: f32, width: f32, ring: f32) -> GO {
  var o: GO; o.pos = vec4(0.0, 0.0, -2.0, 1.0);
  let g = vec2(f32(ii % side), f32(ii / side)) - f32(side) * 0.5;
  let org = floor(F.eye.xz / cell + F.fwd.xz * f32(side) * 0.36);
  let ci = org + g;
  let r = hash22(ci); let r2 = hash22(ci + 71.3);
  let p = (ci + r) * cell;
  let dv = p - F.eye.xz; let dist = length(dv);
  let half = f32(side) * 0.5 * cell;
  if (dist < ring || dot(dv, F.fwd.xz) < -2.5 || dist > half * 1.62) { return o; }
  if (abs(p.x) > F.world.w || abs(p.y) > F.world.w) { return o; }
  let big = fbm(p * 0.045); let dens = smoothstep(0.7, 0.55, fbm(p * 0.09 + 17.0));
  let clump = vnoise(p * 0.55);
  if (r2.x > F.gcol0.a * dens * (0.35 + clump)) { return o; }
  let n = ground_n(p);
  if (n.y < 0.8) { return o; }
  let m = mask(p);
  let fade = smoothstep(half * 1.62, half * 1.1, dist);
  var h = F.gcol1.a * (0.45 + 0.75 * r2.y) * (0.6 + 0.8 * clump) * fade * (1.0 - m.b * 0.8) * (1.0 - m.g);
  if (h < 0.03) { return o; }
  let y0 = height(p);
  if (at_sea() && y0 < 1.15 + 0.3 * r2.y) { return o; }
  let t = f32(vi / 2u) / 3.0; let sd = select(-1.0, 1.0, (vi & 1u) == 1u);
  let ang = r.x * 6.283; let ax = vec2(cos(ang), sin(ang));
  // Always turn a little toward the camera so blades never vanish edge on.
  let vd = normalize(vec2(-dv.y, dv.x) + 0.001); let wd = normalize(mix(ax, vd * sign(dot(ax, vd) + 0.001), 0.6));
  let ph = dot(p, F.wind.xy) * 0.35 - F.eye.w * 2.1;
  let gust = (vnoise(p * 0.08 - F.wind.xy * F.eye.w * 0.9) * 1.4 + 0.25 * sin(ph + r.y * 3.0)) * F.wind.z;
  var lean = vec2(ax.y, -ax.x) * 0.28 * (r2.y - 0.3) + F.wind.xy * gust * 0.42;
  var press = 0.0;
  for (var k = 0; k < 16; k++) {
    let b = F.bend[k]; if (b.w <= 0.0) { break; }
    let q = p - b.xz; let d = length(q);
    if (d < b.w) { let f = (1.0 - d / b.w) * smoothstep(1.6, 0.0, b.y - y0); lean += q / max(d, 0.05) * f * 1.7; press = max(press, f); }
  }
  h *= 1.0 - 0.55 * press;
  let ll = length(lean); let cl = min(ll, 1.1); if (ll > 0.001) { lean *= cl / ll; }
  let ct = t * t;
  let w = width * (1.0 - t * t) * (0.7 + 0.6 * r.y) * (1.0 + dist * 0.018);
  let wp = vec3(p.x + wd.x * w * sd + lean.x * h * ct, y0 + h * t * (1.0 - 0.35 * cl * t) - 0.02, p.y + wd.y * w * sd + lean.y * h * ct);
  o.wp = wp; o.pos = V.vp * vec4(wp, 1.0);
  o.n = normalize(mix(n, vec3(lean.x * -0.6 + wd.y * sd * 0.35, 1.0, lean.y * -0.6 - wd.x * sd * 0.35), 0.5));
  var c = ground_albedo(p, n, y0, vec4(m.r * 0.8, m.g, 0.0, m.a), 0.5);
  c = mix(c * 0.62, c * 1.35 + vec3(0.02, 0.022, 0.0), t) * (0.85 + 0.3 * r2.y);
  c *= 1.0 + gust * t * 0.2;
  o.col = c; o.t = t;
  return o;
}
@vertex fn vs_grass(@builtin(vertex_index) vi: u32, @builtin(instance_index) ii: u32) -> GO { return blade(vi, ii, 300u, 0.17, 0.034, 0.0); }
@vertex fn vs_grass_far(@builtin(vertex_index) vi: u32, @builtin(instance_index) ii: u32) -> GO { return blade(vi, ii, 220u, 0.42, 0.085, 21.0); }
@fragment fn fs_grass(v: GO) -> @location(0) vec4<f32> {
  var s: Surf; s.alb = v.col; s.n = normalize(v.n); s.spec = 0.0; s.rim = 0.12; s.trans = 0.5 * v.t;
  return vec4(fog_apply(shade(s, v.wp), v.wp), 1.0);
}

// ---- free triangles: cloaks and ribbons ------------------------------------------------------
@vertex fn vs_dyn(@location(0) p: vec3<f32>, @location(1) n: vec3<f32>, @location(2) col: vec4<f32>, @location(3) par: vec2<f32>) -> VO {
  var o: VO; o.wp = p; o.pos = V.vp * vec4(p, 1.0); o.nrm = n; o.col = col; o.par = vec4(par.x, par.y, 0.0, 0.0); o.id = 0.0; o.lp = p; return o;
}
@vertex fn vs_dyn_shadow(@location(0) p: vec3<f32>) -> @builtin(position) vec4<f32> { return V.vp * vec4(p, 1.0); }
@fragment fn fs_dyn(v: VO, @builtin(front_facing) ff: bool) -> @location(0) vec4<f32> {
  var fl = normalize(cross(dpdy(v.wp), dpdx(v.wp)));
  if (dot(fl, F.eye.xyz - v.wp) < 0.0) { fl = -fl; }
  var sn = v.nrm; if (dot(sn, sn) < 0.01) { sn = fl; } sn = normalize(sn); if (dot(sn, fl) < 0.0) { sn = -sn; }
  var s: Surf; s.alb = v.col.rgb; s.n = sn; s.alb *= 0.5 + 0.12 * vnoise(v.wp.xz * 9.0 + v.wp.y * 5.0); s.spec = 0.0; s.rim = 0.16; s.trans = 0.12;
  var c = shade(s, v.wp); c = mix(c, v.col.rgb * 1.6, v.par.x); c += (vec3(0.3, 0.25, 0.2) + c * 0.35) * v.par.y * 0.6;
  return vec4(fog_apply(c, v.wp), 1.0);
}
// Blended triangles: nrm.xy is a uv, par.x the look, par.y how additive the colour is.
@fragment fn fs_blend(v: VO) -> @location(0) vec4<f32> {
  let uv = v.nrm.xy; let k = i32(v.par.x + 0.5); var a = v.col.a; var c = v.col.rgb;
  if (k == 1) { // lightning and beams: a hot core with soft edges
    let e = abs(uv.x * 2.0 - 1.0); let core = smoothstep(0.35, 0.05, e); a *= pow(max(1.0 - e, 0.0), 1.8); c = mix(c, vec3(1.0) * max(max(c.r, c.g), c.b), core * 0.85);
  } else if (k == 2) { // blade trails: bright leading edge, torn tail
    let tear = vnoise(vec2(uv.x * 7.0, uv.y * 3.0 + F.eye.w * 3.0)); a *= smoothstep(0.0, 0.25, uv.y) * (1.0 - uv.x) * smoothstep(uv.x * 0.9, uv.x * 0.9 + 0.25, tear + 0.25); c = mix(c, vec3(max(max(c.r, c.g), c.b)) * 1.4, smoothstep(0.8, 1.0, uv.y));
  } else if (k == 3) { // bifrost
    let t = clamp(uv.x, 0.0, 1.0); let h = vec3(abs(t * 6.0 - 3.0) - 1.0, 2.0 - abs(t * 6.0 - 2.0), 2.0 - abs(t * 6.0 - 4.0));
    let flow = vnoise(vec2(uv.y * 5.0 - F.eye.w * 9.0, t * 7.0));
    c = mix(vec3(0.75), clamp(h, vec3(0.0), vec3(1.0)), 0.7) * (0.55 + 0.6 * flow); a *= pow(sin(t * 3.14159), 1.3) * (0.3 + 0.5 * flow);
  } else if (k == 4) { // light pillars
    let e = abs(uv.x * 2.0 - 1.0); a *= pow(max(1.0 - e, 0.0), 2.2) * clamp(1.0 - uv.y, 0.0, 1.0) * (0.75 + 0.25 * vnoise(vec2(uv.x * 6.0, uv.y * 5.0 - F.eye.w * 0.8)));
  }
  else if (k == 5) { // soft orbs of light
    let e = length(uv * 2.0 - 1.0); a *= pow(max(1.0 - e, 0.0), 2.2);
  }
  // A blade or a beam that crosses the lens must not blind anybody.
  a *= smoothstep(1.0, 6.0, distance(F.eye.xyz, v.wp));
  if (v.par.y > 0.5) { a = clamp(a, 0.0, 1.0) * 0.6; return vec4(min(c, vec3(1.7)) * a, a * 0.35); }
  return vec4(c * a, a * (1.0 - v.par.y));
}

// ---- ground decals: telegraphs, rings, rune circles --------------------------------------------
// three vec4s each: (x, z, radius, rotation) (rgba) (kind, progress, param, additive)
struct DO { @builtin(position) pos: vec4<f32>, @location(0) q: vec2<f32>, @location(1) @interpolate(flat) col: vec4<f32>, @location(2) @interpolate(flat) par: vec4<f32>, @location(3) wp: vec3<f32> };
@vertex fn vs_decal(@builtin(vertex_index) vi: u32, @builtin(instance_index) ii: u32) -> DO {
  let d = decals[ii * 3u]; let n = 14u; let quad = vi / 6u; let c = array<vec2<u32>, 6>(vec2(0u, 0u), vec2(1u, 0u), vec2(1u, 1u), vec2(0u, 0u), vec2(1u, 1u), vec2(0u, 1u))[vi % 6u];
  let g = vec2(f32(quad % n + c.x), f32(quad / n + c.y)) / f32(n) * 2.0 - 1.0;
  let s = sin(d.w); let co = cos(d.w); let q = g * 1.04;
  let w = d.xy + vec2(q.x * co - q.y * s, q.x * s + q.y * co) * d.z;
  var o: DO; o.q = q; o.col = decals[ii * 3u + 1u]; o.par = decals[ii * 3u + 2u];
  let up = 0.06 + 0.02 * d.z * 0.3 + f32(ii % 8u) * 0.004;
  o.wp = vec3(w.x, top(w) + up, w.y); o.pos = V.vp * vec4(o.wp, 1.0);
  return o;
}
fn seg(p: vec2<f32>, a: vec2<f32>, b: vec2<f32>) -> f32 { let pa = p - a; let ba = b - a; let h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0); return length(pa - ba * h); }
@fragment fn fs_decal(v: DO) -> @location(0) vec4<f32> {
  let r = length(v.q); let k = i32(v.par.x + 0.5); let t = v.par.y; let aa = fwidth(r) * 1.2; let ang = atan2(v.q.y, v.q.x);
  if (r > 1.03) { discard; }
  var a = 0.0; var c = v.col.rgb;
  if (k == 0) { // danger: a fill that grows to the rim, which is when it lands
    let rim = smoothstep(0.93 - aa, 0.95, r) * smoothstep(1.0, 1.0 - aa, r);
    let fill = smoothstep(t + aa, t - aa, r);
    let dash = 0.75 + 0.25 * step(0.5, fract(ang * 3.8197 + F.eye.w * 0.6));
    a = max(rim * dash, fill * (0.28 + 0.3 * r * r)) + smoothstep(0.03 + aa, 0.0, abs(r - t)) * 0.6; a *= step(r, 1.0);
  } else if (k == 1) { // expanding ring
    a = smoothstep(v.par.z, 0.0, abs(r - 0.93)) * smoothstep(1.0, 0.97, r);
  } else if (k == 2) { // rune circle
    let e = abs(r - 0.93); a = smoothstep(0.018 + aa, 0.006, e) + 0.8 * smoothstep(0.012 + aa, 0.003, abs(r - 0.74));
    let n = 12.0; let q = fract((ang + F.eye.w * 0.25) / 6.28318 * n); let id = floor((ang + F.eye.w * 0.25) / 6.28318 * n);
    let lp = vec2((q - 0.5) * 6.28318 / n * 0.83 * 9.0, (r - 0.835) * 14.0);
    let h = hash22(vec2(id + 40.0, 3.0));
    let g = min(seg(lp, vec2(-0.5, -0.9), vec2(-0.5, 0.9)), min(seg(lp, vec2(-0.5, 0.9 * h.x), vec2(0.6, h.y * 1.4 - 0.5)), seg(lp, vec2(0.6, h.y * 1.4 - 0.5), vec2(-0.5, -0.9 + h.x))));
    a += smoothstep(0.24, 0.1, g) * step(abs(r - 0.835), 0.09); a += 0.1 * (1.0 - r) + 0.12 * smoothstep(0.6, 0.93, r); a *= step(r, 1.0);
  } else if (k == 3) { // danger wedge: param is the half angle, pointing along +x
    let da = abs(ang); let edge = v.par.z; if (da > edge || r > 1.0) { discard; }
    let e = min((edge - da) * r, 1.0 - r); a = smoothstep(0.03 + aa, 0.0, e) + select(0.0, 0.34, r < t) ;
  } else if (k == 4) { // danger lane along +x: param is the half width
    let y = abs(v.q.y) / v.par.z; if (y > 1.0 || v.q.x < 0.0 || v.q.x > 1.0) { discard; }
    let chev = step(0.55, fract(v.q.x * 7.0 - y * 0.45 - F.eye.w * 2.4));
    a = smoothstep(0.86, 0.97, y) + select(0.12, 0.42, v.q.x < t) * (0.6 + 0.6 * chev);
  } else if (k == 5) { // soft blob
    a = pow(max(1.0 - r, 0.0), 1.5);
  } else if (k == 6) { // charge circle: param is the arc filled
    let f = fract(ang / 6.28318 + 0.75); a = smoothstep(0.03 + aa, 0.015, abs(r - 0.94)) * select(0.3, 1.2, f < t) + 0.12 * step(r, 0.94) * t;
  } else if (k == 7) { // frost cone
    let da = abs(ang); if (da > v.par.z || r > t) { discard; } let ns = vnoise(vec2(ang * 9.0, r * 5.0 - F.eye.w * 6.0)); a = smoothstep(v.par.z, v.par.z * 0.6, da) * ns * smoothstep(t, t * 0.7, r);
  }
  a = clamp(a * v.col.a, 0.0, 1.0);
  return vec4(c * a, a * (1.0 - v.par.w));
}

// ---- particles: ballistics solved in the vertex shader ------------------------------------------
// four vec4s: (x, y, z, birth) (vx, vy, vz, life) (rgb, size) (gravity, drag, kind, seed)
struct PO { @builtin(position) pos: vec4<f32>, @location(0) q: vec2<f32>, @location(1) col: vec4<f32>, @location(2) @interpolate(flat) k: vec2<f32>, @location(3) wp: vec3<f32> };
fn part_at(i: u32, age: f32) -> vec3<f32> {
  let p = parts[i * 4u]; let v = parts[i * 4u + 1u]; let g = parts[i * 4u + 3u];
  let d = max(g.y, 0.001); let k = (1.0 - exp(-d * age)) / d;
  var w = p.xyz + v.xyz * k; w.y -= g.x * (age - k) / d;
  return w;
}
@vertex fn vs_part(@builtin(vertex_index) vi: u32, @builtin(instance_index) i: u32) -> PO {
  var o: PO; o.pos = vec4(0.0, 0.0, -2.0, 1.0);
  let p = parts[i * 4u]; let v = parts[i * 4u + 1u]; let age = F.eye.w - p.w;
  if (age < 0.0 || age >= v.w || v.w <= 0.0) { return o; }
  let cs = parts[i * 4u + 2u]; let g = parts[i * 4u + 3u]; let t = age / v.w; let kind = i32(g.z);
  let c = array<vec2<f32>, 6>(vec2(-1.0, -1.0), vec2(1.0, -1.0), vec2(1.0, 1.0), vec2(-1.0, -1.0), vec2(1.0, 1.0), vec2(-1.0, 1.0))[vi];
  var w = part_at(i, age); var size = cs.w; var a = 1.0;
  let gy = top(w.xz); let landed = w.y < gy + 0.03;
  var ax = F.right.xyz; var ay = F.up.xyz; var len = 1.0;
  if (kind == 0) { // spark: stretched along its flight
    let w2 = part_at(i, max(age - 0.035, 0.0)); let dir = w - w2; let l = length(dir);
    if (l > 0.001) { ay = dir / l; ax = normalize(cross(ay, F.eye.xyz - w)); len = 1.0 + l / size * 0.6; }
    a = 1.0 - t * t; size *= 1.0 - 0.7 * t; if (landed) { w.y = gy + 0.04; }
  } else if (kind == 1) { // smoke and dust
    size *= 0.5 + 1.6 * sqrt(t); a = (1.0 - t) * smoothstep(0.0, 0.12, t); w.y = max(w.y, gy + size * 0.3);
    let s = sin(g.w * 6.28 + t * 1.5); let co = cos(g.w * 6.28 + t * 1.5); let r = ax; ax = r * co + ay * s; ay = ay * co - r * s;
  } else if (kind == 2) { // blood drop: stretched in flight, flat when it lands
    if (landed) { w.y = gy + 0.05; ax = vec3(1.0, 0.0, 0.0); ay = vec3(0.0, 0.0, 1.0); size *= 1.3; a = 1.0 - smoothstep(0.6, 1.0, t); }
    else { let w2 = part_at(i, max(age - 0.04, 0.0)); let dir = w - w2; let l = length(dir); if (l > 0.001) { ay = dir / l; ax = normalize(cross(ay, F.eye.xyz - w)); len = 1.0 + min(l / size, 5.0) * 0.5; } }
  } else if (kind == 3) { // floating mote
    w += vec3(sin(age * 2.0 + g.w * 20.0), sin(age * 1.3 + g.w * 9.0) * 0.5, cos(age * 1.7 + g.w * 14.0)) * 0.25; a = sin(t * 3.14159); if (landed) { w.y = gy + 0.05; }
  } else if (kind == 4) { // flash
    size *= 0.4 + 0.9 * sqrt(t); a = (1.0 - t) * (1.0 - t);
  } else if (kind == 5) { // flame lick
    size *= mix(1.1, 0.25, t); a = smoothstep(0.0, 0.1, t) * (1.0 - t); len = 1.5;
  }
  let wp = w + ax * c.x * size + ay * c.y * size * len;
  o.wp = wp; o.q = c; o.col = vec4(cs.rgb, a); o.k = vec2(g.z, g.w); o.pos = V.vp * vec4(wp, 1.0);
  return o;
}
@fragment fn fs_part(v: PO) -> @location(0) vec4<f32> {
  let r = length(v.q); let k = i32(v.k.x); if (r > 1.0) { discard; }
  var a = v.col.a; var c = v.col.rgb; var add = 1.0;
  if (k == 0) { a *= pow(max(1.0 - r, 0.0), 1.4); c = mix(c, vec3(max(max(c.r, c.g), c.b)), smoothstep(0.5, 0.0, r) * 0.6); }
  else if (k == 1) {
    let n = vnoise(v.q * 1.8 + v.k.y * 40.0); a *= smoothstep(1.0, 0.25, r + (n - 0.5) * 0.7) * 0.5; add = 0.0;
    let li = F.suncol.rgb * F.sun.w * 0.35 + F.amb_up.rgb + point_lights(v.wp, vec3(0.0, 1.0, 0.0), 1.0); c = fog_apply(c * li, v.wp);
  } else if (k == 2) { a *= step(r + (vnoise(v.q * 2.6 + v.k.y * 50.0) - 0.5) * 0.9, 0.72); add = 0.0; let li = F.suncol.rgb * F.sun.w * 0.5 + F.amb_up.rgb; c = c * li * (0.8 + 0.6 * step(length(v.q - vec2(-0.3, 0.35)), 0.3)); c = fog_apply(c, v.wp); }
  else if (k == 3) { a *= pow(max(1.0 - r, 0.0), 2.0); }
  else if (k == 4) { a *= pow(max(1.0 - r, 0.0), 1.6); }
  else { let n = vnoise(v.q * 2.2 + vec2(v.k.y * 30.0, -F.eye.w * 4.0)); a *= smoothstep(1.0, 0.2, r + n * 0.35); c = mix(c, vec3(1.6, 1.1, 0.35) * max(c.r, 0.6), smoothstep(0.7, 0.0, r)); }
  // Light in the air covers a little of what is behind it, so a hundred sparks never add up to white.
  if (add > 0.5) { a *= 0.62; return vec4(min(c, vec3(1.5)) * a, a * 0.45); }
  return vec4(c * a, a * (1.0 - add));
}

// ---- gibs: small solid chunks with the same ballistics --------------------------------------------
@vertex fn vs_chunk(@location(0) lp: vec3<f32>, @location(1) n: vec3<f32>, @location(2) aux: vec2<f32>, @builtin(instance_index) i: u32) -> VO {
  var o: VO; o.pos = vec4(0.0, 0.0, -2.0, 1.0);
  let p = parts[i * 4u]; let v = parts[i * 4u + 1u]; let age = F.eye.w - p.w;
  if (age < 0.0 || age >= v.w || v.w <= 0.0) { return o; }
  let cs = parts[i * 4u + 2u]; let g = parts[i * 4u + 3u];
  // Find roughly when it meets the ground, then let it rest there.
  var ta = age; var w = part_at(i, age); let gy = top(w.xz);
  var rest = 0.0;
  if (w.y < gy + cs.w * 0.4) { w.y = gy + cs.w * 0.4; rest = 1.0; }
  let spin = (g.w - 0.5) * 24.0 * select(age, min(age, 0.8), rest > 0.5);
  let ax = normalize(vec3(g.w - 0.5, 0.6, fract(g.w * 7.0) - 0.5)); let s = sin(spin); let co = cos(spin);
  let q = lp * vec3(1.0, 0.6 + 0.6 * fract(g.w * 13.0), 0.8);
  let rp = q * co + cross(ax, q) * s + ax * dot(ax, q) * (1.0 - co);
  let rn = n * co + cross(ax, n) * s + ax * dot(ax, n) * (1.0 - co);
  let sz = cs.w * smoothstep(1.0, 0.8, age / v.w);
  o.wp = w + rp * sz; o.pos = V.vp * vec4(o.wp, 1.0); o.nrm = rn; o.col = vec4(cs.rgb, 1.0); o.par = vec4(max(g.z - 10.0, 0.0), 0.0, 0.0, 0.0); o.id = g.w;
  return o;
}

// ---- weather: a box of flakes that wraps around the camera -------------------------------------------
@vertex fn vs_weather(@builtin(vertex_index) vi: u32, @builtin(instance_index) i: u32) -> PO {
  var o: PO; let kind = i32(F.weather.x + 0.5);
  let h = vec3(hash11(f32(i) * 1.37 + 0.5), hash11(f32(i) * 2.11 + 7.1), hash11(f32(i) * 3.73 + 3.3));
  let box = vec3(44.0, 24.0, 44.0); let t = F.eye.w;
  var vel = vec3(F.wind.x, 0.0, F.wind.y) * F.wind.z * 3.0 + vec3(0.0, -1.0, 0.0) * F.weather.z * (0.7 + 0.6 * h.x);
  var p = h * box + vel * t;
  p += vec3(sin(t * 0.9 + h.y * 40.0), 0.0, cos(t * 0.8 + h.z * 40.0)) * select(0.7, 0.0, kind == 2);
  let c0 = F.eye.xyz + F.fwd.xyz * 14.0; p = c0 + (fract((p - c0) / box) - 0.5) * box;
  let c = array<vec2<f32>, 6>(vec2(-1.0, -1.0), vec2(1.0, -1.0), vec2(1.0, 1.0), vec2(-1.0, -1.0), vec2(1.0, 1.0), vec2(-1.0, 1.0))[vi];
  var ax = F.right.xyz; var ay = F.up.xyz; var len = 1.0; let size = F.weather.w * (0.5 + h.z);
  if (kind == 2) { ay = normalize(vel); ax = normalize(cross(ay, F.eye.xyz - p)); len = 34.0; }
  let wp = p + ax * c.x * size + ay * c.y * size * len;
  o.q = c; o.wp = wp; o.pos = V.vp * vec4(wp, 1.0); o.k = vec2(F.weather.x, h.x);
  var a = smoothstep(0.6, 3.5, dot(p - F.eye.xyz, F.fwd.xyz)) * step(top(p.xz), p.y);
  if (kind == 3 || kind == 5) { a *= 0.4 + 0.6 * sin(t * (2.0 + h.y * 4.0) + h.x * 30.0); }
  o.col = vec4(1.0, 1.0, 1.0, a);
  return o;
}
@fragment fn fs_weather(v: PO) -> @location(0) vec4<f32> {
  let k = i32(F.weather.x + 0.5); let r = length(v.q); if (r > 1.0) { discard; }
  var a = max(v.col.a, 0.0) * (1.0 - r); let li = F.suncol.rgb * F.sun.w * 0.4 + F.amb_up.rgb * 1.2;
  if (k == 1) { let c = vec3(0.95) * li; a *= 0.85; return vec4(c * a, a); }          // snow
  if (k == 2) { let c = vec3(0.55, 0.65, 0.8) * li; a *= 0.3; return vec4(c * a, a * 0.5); } // rain
  if (k == 3) { return vec4(vec3(3.0, 0.75, 0.12) * a, 0.0); }                          // embers
  if (k == 4) { let c = vec3(0.16, 0.15, 0.15) * li; a *= 0.8; return vec4(c * a, a); }  // ash
  return vec4(vec3(0.25, 1.5, 0.85) * a * 0.8, 0.0);                                     // spirit motes
}

// ---- sky -----------------------------------------------------------------------------------------------
struct SO { @builtin(position) pos: vec4<f32>, @location(0) d: vec3<f32> };
@vertex fn vs_sky(@builtin(vertex_index) vi: u32) -> SO {
  let q = vec2(f32((vi << 1u) & 2u), f32(vi & 2u)) * 2.0 - 1.0; var o: SO; o.pos = vec4(q, 0.0, 1.0);
  o.d = F.fwd.xyz + F.right.xyz * q.x * F.right.w + F.up.xyz * q.y * F.up.w; return o;
}
@fragment fn fs_sky(v: SO) -> @location(0) vec4<f32> {
  let d = normalize(v.d); var c = sky_color(d); let t = F.eye.w; let up = max(d.y, 0.0);
  if (F.skytop.a > 0.0 && d.y > 0.0) {
    let sp = d.xz / (0.35 + d.y) * 60.0; let id = floor(sp); let h = hash22(id); let q = fract(sp) - 0.2 - 0.6 * hash22(id + 5.0);
    c += vec3(0.8, 0.9, 1.0) * smoothstep(0.1, 0.0, length(q)) * step(0.86, h.x) * F.skytop.a * smoothstep(0.02, 0.3, d.y) * (0.6 + 0.4 * sin(t * 2.0 + h.y * 40.0)) * 1.6;
  }
  // sun or moon
  let s = dot(d, F.sun.xyz); let sz = F.suncol.a; let bm = F.amb_dn.a;
  if (sz > 0.0) {
    let disc = smoothstep(cos(sz), cos(sz * 0.94), s);
    let tx = normalize(cross(F.sun.xyz, vec3(0.0, 1.0, 0.0))); let ty = cross(tx, F.sun.xyz); let mq = vec2(dot(d, tx), dot(d, ty)) / sz;
    let crater = 0.65 + 0.55 * fbm(mq * 2.6 + 4.0);
    let plain = F.suncol.rgb * 5.0; let moon = mix(vec3(0.8, 0.88, 1.0) * 1.5, vec3(2.6, 0.12, 0.06), bm) * crater;
    c = mix(c, mix(plain, moon, step(0.05, sz)), disc);
    c += mix(F.suncol.rgb, vec3(1.0, 0.06, 0.04), bm) * pow(max(s, 0.0), 220.0 / (1.0 + sz * 40.0)) * 0.55;
  }
  if (F.amb_up.a > 0.0 && d.y > 0.03) {
    var au = vec3(0.0);
    for (var i = 0; i < 10; i++) {
      let h = 0.75 + f32(i) * 0.06; let p = d.xz / (d.y + 0.25) * h * 2.2;
      let w = vec2(p.x + 0.6 * sin(p.y * 0.8 + t * 0.12), p.y * 0.35);
      let band = pow(max(1.0 - abs(fbm(w + vec2(t * 0.03, 0.0)) - 0.5) * 9.0, 0.0), 2.0);
      let f = f32(i) / 10.0; au += mix(vec3(0.1, 1.0, 0.5), mix(vec3(0.45, 0.2, 1.0), vec3(1.0, 0.1, 0.2), bm), f) * band * (1.0 - f) * 0.2;
    }
    c += au * F.amb_up.a * smoothstep(0.03, 0.25, d.y);
  }
  if (F.skyhor.a > 0.0 && d.y > 0.0) {
    let p = d.xz / (d.y + 0.12) * 0.9 + F.wind.xy * t * 0.02; let n = fbm(p + fbm(p * 2.0) * 0.6); let n2 = fbm(p + F.sun.xz * 0.12 + fbm(p * 2.0) * 0.6);
    let cov = smoothstep(1.0 - F.skyhor.a, 1.25 - F.skyhor.a, n + 0.28); let lit = clamp(0.5 + (n - n2) * 4.0, 0.0, 1.0);
    let cc = mix(F.skyhor.rgb * 0.6, F.skyhor.rgb * 1.05 + F.suncol.rgb * F.sun.w * 0.28 * (0.4 + pow(max(s, 0.0), 4.0)), lit);
    c = mix(c, cc, cov * smoothstep(0.0, 0.22, d.y) * 0.85);
  }
  let hz = exp(-max(d.y, 0.0) * 9.0); let fc = F.fog.rgb + F.suncol.rgb * F.fog2.w * pow(max(s, 0.0), 5.0) * 0.35;
  c = mix(c, fc, hz * clamp(F.fog.a * 45.0, 0.0, 0.95));
  return vec4(c, 1.0);
}
