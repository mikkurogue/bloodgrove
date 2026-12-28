@group(2) @binding(0) var dt: DEPTH_T;
@vertex fn vs_d(@builtin(vertex_index) vi: u32) -> @builtin(position) vec4<f32> { return vec4(vec2(f32((vi << 1u) & 2u), f32(vi & 2u)) * 2.0 - 1.0, 0.0, 1.0); }
@fragment fn fs_d(@builtin(position) p: vec4<f32>) -> @location(0) vec4<f32> {
  // Things fade near the lens as a pattern of dots, and dots read as deep holes. The pattern opens at these two
  // corners of every four by four block first, so the far side of them is the truth.
  let q = vec2<i32>(p.xy * 2.0); let b = q / 4 * 4; let top = vec2<i32>(textureDimensions(dt)) - 1;
  let z = min(textureLoad(dt, q, 0), min(textureLoad(dt, min(b + vec2(0, 3), top), 0), textureLoad(dt, min(b + vec2(2, 1), top), 0))); return vec4(select(F.fwd.w / z, 1000.0, z < 0.00002), 0.0, 0.0, 1.0);
}
