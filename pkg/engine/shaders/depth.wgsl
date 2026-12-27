@group(2) @binding(0) var dt: DEPTH_T;
@vertex fn vs_d(@builtin(vertex_index) vi: u32) -> @builtin(position) vec4<f32> { return vec4(vec2(f32((vi << 1u) & 2u), f32(vi & 2u)) * 2.0 - 1.0, 0.0, 1.0); }
@fragment fn fs_d(@builtin(position) p: vec4<f32>) -> @location(0) vec4<f32> {
  let z = textureLoad(dt, vec2<i32>(p.xy * 2.0), 0); return vec4(select(F.fwd.w / z, 1000.0, z < 0.00002), 0.0, 0.0, 1.0);
}
