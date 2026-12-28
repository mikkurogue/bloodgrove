// Bloodgrove engine: opens a window, uploads flat arrays and runs a fixed list of passes.
// Every decision about what to draw is made in Blood; this file only knows how.
#include "engine.h"
#define STB_TRUETYPE_IMPLEMENTATION
#define STBTT_STATIC
#define STBTT_malloc(x, u) ((void)(u), SDL_malloc(x))
#define STBTT_free(x, u) ((void)(u), SDL_free(x))
#define STBTT_assert(x) ((void)0)
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunused-function"
#include <stb_truetype.h>
#pragma clang diagnostic pop

#define SV(s) (WGPUStringView){ (s), WGPU_STRLEN }
#define ARR(a) (sizeof(a) / sizeof((a)[0]))
#define HDR WGPUTextureFormat_RGBA16Float
#define DEPTH WGPUTextureFormat_Depth32Float
#define FRAME_FLOATS 304u
#define PARTS 65536u
#define CHUNKS 16384u
#define BLOOMS 6
#define SLOTS 32

static const char common_src[] = {
#embed "shaders/common.wgsl"
    , 0 };
static const char scene_src[] = {
#embed "shaders/scene.wgsl"
    , 0 };
static const char post_src[] = {
#embed "shaders/post.wgsl"
    , 0 };
static const char depth_src[] = {
#embed "shaders/depth.wgsl"
    , 0 };
static const char ui_src[] = {
#embed "shaders/ui.wgsl"
    , 0 };

typedef struct { WGPUBuffer b; uint64_t cap; WGPUBufferUsage use; } Buf;
typedef struct { WGPUTexture t; WGPUTextureView v; uint32_t w, h; } Tex;
typedef struct { uint32_t base, first, count; } Mesh;

enum { P_INST, P_TERRAIN, P_DYN, P_CHUNK, P_GRASS, P_GRASSF, P_SKY, P_DECAL, P_BLEND, P_PART, P_WEATHER,
       P_SINST, P_STERRAIN, P_SDYN, P_DEPTH, P_AO, P_AOBLUR, P_DOWN, P_UP, P_SHAFT, P_COMP, P_FINAL, P_UI, P_COUNT };

static struct {
    SDL_Window *win;
    WGPUInstance inst; WGPUSurface surf; WGPUAdapter ad; WGPUDevice dev; WGPUQueue q;
    WGPUTextureFormat fmt;
    uint32_t w, h, rw, rh, msaa, shadow;
    float scale;
    bool vsync, configured, headless, dead, ts;
    char info[256], err[1024];
    WGPUBindGroupLayout l0, l1, l2, ld, lu;
    WGPUPipelineLayout pls, plp, pld, plu;
    WGPURenderPipeline p[P_COUNT];
    WGPUShaderModule mscene, mpost, mui;
    Buf frame, insts, lights, grid, parts, decals, verts, idx, dyno, dynb, slots, uiq, uiu;
    Tex heights, mask, sh, dummy, color, depth, hdr, lin, ao, aob, shaft, ldr, out, bloom[BLOOMS], bup[BLOOMS], atlas, white;
    WGPUTextureView shv[3];
    WGPUSampler lin_s, cmp_s;
    WGPUBindGroup g0, g0s, g1, gd, gao, gaob, gsh, gcomp, gfin, gdown[BLOOMS], gup[BLOOMS], gui;
    bool g0_dirty, gui_dirty;
    Mesh mesh[1024]; uint32_t nmesh, nvert, nidx;
    uint32_t part_at, chunk_at;
    uint32_t heights_n, mask_n;
    uint64_t gpu_ns; WGPUQuerySet qs; WGPUBuffer qb, qr; int qstate;
    SDL_Gamepad *pad;
    char title[64];
} E;

static void on_error(WGPUDevice const *d, WGPUErrorType t, WGPUStringView m, void *a, void *b) {
    (void)d; (void)t; (void)a; (void)b;
    if (!E.err[0]) SDL_snprintf(E.err, sizeof E.err, "%.*s", (int)(m.length == WGPU_STRLEN ? SDL_strlen(m.data) : m.length), m.data);
    SDL_Log("wgpu: %.*s", (int)(m.length == WGPU_STRLEN ? SDL_strlen(m.data) : m.length), m.data);
}
static void on_lost(WGPUDevice const *d, WGPUDeviceLostReason r, WGPUStringView m, void *a, void *b) {
    (void)d; (void)m; (void)a; (void)b;
    if (r != WGPUDeviceLostReason_Destroyed && r != WGPUDeviceLostReason_CallbackCancelled) { E.dead = true; SDL_strlcpy(E.err, "The graphics device was lost.", sizeof E.err); }
}
static void on_adapter(WGPURequestAdapterStatus s, WGPUAdapter ad, WGPUStringView m, void *a, void *b) { (void)m; (void)b; if (s == WGPURequestAdapterStatus_Success) *(WGPUAdapter *)a = ad; }
static void on_device(WGPURequestDeviceStatus s, WGPUDevice d, WGPUStringView m, void *a, void *b) {
    (void)b; if (s == WGPURequestDeviceStatus_Success) *(WGPUDevice *)a = d;
    else SDL_snprintf(E.err, sizeof E.err, "%.*s", (int)(m.length == WGPU_STRLEN ? SDL_strlen(m.data) : m.length), m.data);
}

// ---- resources --------------------------------------------------------------------------------
static bool reserve(Buf *b, uint64_t need, WGPUBufferUsage use) {
    if (need < 256) need = 256;
    if (b->b && b->cap >= need) return false;
    if (b->b) wgpuBufferRelease(b->b);
    uint64_t cap = b->cap ? b->cap : 4096;
    while (cap < need) cap *= 2;
    WGPUBufferDescriptor d = WGPU_BUFFER_DESCRIPTOR_INIT;
    d.size = cap; d.usage = use | WGPUBufferUsage_CopyDst;
    b->b = wgpuDeviceCreateBuffer(E.dev, &d); b->cap = cap; b->use = use;
    return true;
}
static void upload(Buf *b, const void *p, uint64_t n) { if (n) wgpuQueueWriteBuffer(E.q, b->b, 0, p, n); }

static void tex_free(Tex *t) { if (t->v) wgpuTextureViewRelease(t->v); if (t->t) { wgpuTextureDestroy(t->t); wgpuTextureRelease(t->t); } *t = (Tex){0}; }
static void tex_make(Tex *t, uint32_t w, uint32_t h, uint32_t layers, uint32_t samples, WGPUTextureFormat f, WGPUTextureUsage u) {
    tex_free(t);
    WGPUTextureDescriptor d = WGPU_TEXTURE_DESCRIPTOR_INIT;
    d.size = (WGPUExtent3D){ w ? w : 1, h ? h : 1, layers }; d.format = f; d.usage = u; d.sampleCount = samples; d.mipLevelCount = 1; d.dimension = WGPUTextureDimension_2D;
    t->t = wgpuDeviceCreateTexture(E.dev, &d); t->w = d.size.width; t->h = d.size.height;
    WGPUTextureViewDescriptor v = WGPU_TEXTURE_VIEW_DESCRIPTOR_INIT;
    if (layers > 1) v.dimension = WGPUTextureViewDimension_2DArray;
    t->v = wgpuTextureCreateView(t->t, &v);
}
static void tex_write(Tex *t, uint32_t x, uint32_t y, uint32_t w, uint32_t h, uint32_t bpp, uint32_t stride, const uint8_t *px, size_t n) {
    WGPUTexelCopyTextureInfo dst = WGPU_TEXEL_COPY_TEXTURE_INFO_INIT; dst.texture = t->t; dst.origin = (WGPUOrigin3D){ x, y, 0 };
    WGPUTexelCopyBufferLayout l = { .offset = 0, .bytesPerRow = stride, .rowsPerImage = h };
    WGPUExtent3D e = { w, h, 1 }; (void)bpp;
    wgpuQueueWriteTexture(E.q, &dst, px, n, &l, &e);
}

static WGPUShaderModule module(const char *a, const char *b, const char *name) {
    size_t n = SDL_strlen(a) + SDL_strlen(b) + 2; char *s = SDL_malloc(n); SDL_snprintf(s, n, "%s\n%s", a, b);
    WGPUShaderSourceWGSL w = { .chain = { .sType = WGPUSType_ShaderSourceWGSL }, .code = SV(s) };
    WGPUShaderModuleDescriptor d = { .nextInChain = &w.chain, .label = SV(name) };
    WGPUShaderModule m = wgpuDeviceCreateShaderModule(E.dev, &d); SDL_free(s); return m;
}
static WGPUBindGroupLayoutEntry le(uint32_t b) { WGPUBindGroupLayoutEntry e = {0}; e.binding = b; e.visibility = WGPUShaderStage_Vertex | WGPUShaderStage_Fragment; return e; }
static WGPUBindGroupLayoutEntry lbuf(uint32_t b, WGPUBufferBindingType t, bool dyn) { WGPUBindGroupLayoutEntry e = le(b); e.buffer.type = t; e.buffer.hasDynamicOffset = dyn; return e; }
static WGPUBindGroupLayoutEntry ltex(uint32_t b, WGPUTextureSampleType t, WGPUTextureViewDimension d, bool ms) { WGPUBindGroupLayoutEntry e = le(b); e.texture.sampleType = t; e.texture.viewDimension = d; e.texture.multisampled = ms; return e; }
static WGPUBindGroupLayoutEntry lsam(uint32_t b, WGPUSamplerBindingType t) { WGPUBindGroupLayoutEntry e = le(b); e.sampler.type = t; return e; }
static WGPUBindGroupLayout layout(const WGPUBindGroupLayoutEntry *e, size_t n) { WGPUBindGroupLayoutDescriptor d = { .entryCount = n, .entries = e }; return wgpuDeviceCreateBindGroupLayout(E.dev, &d); }
static WGPUBindGroupEntry bbuf(uint32_t b, WGPUBuffer f, uint64_t size) { return (WGPUBindGroupEntry){ .binding = b, .buffer = f, .size = size }; }
static WGPUBindGroupEntry btex(uint32_t b, WGPUTextureView v) { return (WGPUBindGroupEntry){ .binding = b, .textureView = v }; }
static WGPUBindGroupEntry bsam(uint32_t b, WGPUSampler s) { return (WGPUBindGroupEntry){ .binding = b, .sampler = s }; }
static void group(WGPUBindGroup *g, WGPUBindGroupLayout l, const WGPUBindGroupEntry *e, size_t n) {
    if (*g) wgpuBindGroupRelease(*g);
    WGPUBindGroupDescriptor d = { .layout = l, .entryCount = n, .entries = e }; *g = wgpuDeviceCreateBindGroup(E.dev, &d);
}
static void group4(WGPUBindGroup *g, WGPUTextureView a, WGPUTextureView b, WGPUTextureView c, WGPUTextureView d) {
    WGPUBindGroupEntry e[] = { bsam(0, E.lin_s), btex(1, a), btex(2, b ? b : E.white.v), btex(3, c ? c : E.white.v), btex(4, d ? d : E.white.v) };
    group(g, E.l2, e, 5);
}

// ---- pipelines --------------------------------------------------------------------------------
typedef struct { WGPUPipelineLayout pl; WGPUShaderModule m; const char *vs, *fs; int verts; WGPUTextureFormat out; int blend; bool depth, dwrite, always; uint32_t ms; bool strip, shadow; } PD;
static WGPURenderPipeline pipe_make(PD d) {
    static const WGPUVertexAttribute am[] = { { .format = WGPUVertexFormat_Float32x3, .offset = 0, .shaderLocation = 0 }, { .format = WGPUVertexFormat_Float32x3, .offset = 12, .shaderLocation = 1 }, { .format = WGPUVertexFormat_Float32x2, .offset = 24, .shaderLocation = 2 } };
    static const WGPUVertexAttribute ad[] = { { .format = WGPUVertexFormat_Float32x3, .offset = 0, .shaderLocation = 0 }, { .format = WGPUVertexFormat_Float32x3, .offset = 12, .shaderLocation = 1 }, { .format = WGPUVertexFormat_Float32x4, .offset = 24, .shaderLocation = 2 }, { .format = WGPUVertexFormat_Float32x2, .offset = 40, .shaderLocation = 3 } };
    WGPUVertexBufferLayout vb = d.verts == 1 ? (WGPUVertexBufferLayout){ .stepMode = WGPUVertexStepMode_Vertex, .arrayStride = 32, .attributeCount = 3, .attributes = am }
                                            : (WGPUVertexBufferLayout){ .stepMode = WGPUVertexStepMode_Vertex, .arrayStride = 48, .attributeCount = 4, .attributes = ad };
    WGPUBlendState bl = { .color = { WGPUBlendOperation_Add, WGPUBlendFactor_One, WGPUBlendFactor_OneMinusSrcAlpha }, .alpha = { WGPUBlendOperation_Add, WGPUBlendFactor_One, WGPUBlendFactor_OneMinusSrcAlpha } };
    WGPUBlendState ad2 = { .color = { WGPUBlendOperation_Add, WGPUBlendFactor_One, WGPUBlendFactor_One }, .alpha = { WGPUBlendOperation_Add, WGPUBlendFactor_One, WGPUBlendFactor_One } };
    WGPUColorTargetState ct = { .format = d.out, .blend = d.blend == 1 ? &bl : d.blend == 2 ? &ad2 : NULL, .writeMask = WGPUColorWriteMask_All };
    WGPUFragmentState fs = { .module = d.m, .entryPoint = SV(d.fs), .targetCount = 1, .targets = &ct };
    WGPUDepthStencilState ds = WGPU_DEPTH_STENCIL_STATE_INIT;
    ds.format = DEPTH; ds.depthWriteEnabled = d.dwrite ? WGPUOptionalBool_True : WGPUOptionalBool_False;
    ds.depthCompare = d.shadow ? WGPUCompareFunction_Less : WGPUCompareFunction_GreaterEqual;
    if (d.shadow) { ds.depthBias = 2; ds.depthBiasSlopeScale = 2.0f; }
    WGPURenderPipelineDescriptor p = WGPU_RENDER_PIPELINE_DESCRIPTOR_INIT;
    p.layout = d.pl; p.vertex.module = d.m; p.vertex.entryPoint = SV(d.vs); p.vertex.bufferCount = d.verts ? 1 : 0; p.vertex.buffers = &vb;
    p.primitive.topology = d.strip ? WGPUPrimitiveTopology_TriangleStrip : WGPUPrimitiveTopology_TriangleList;
    p.primitive.cullMode = WGPUCullMode_None; p.primitive.frontFace = WGPUFrontFace_CCW; p.primitive.unclippedDepth = false;
    if (d.depth) p.depthStencil = &ds;
    p.multisample.count = d.ms ? d.ms : 1; p.multisample.mask = 0xffffffffu;
    if (d.fs) p.fragment = &fs;
    return wgpuDeviceCreateRenderPipeline(E.dev, &p);
}
static void pipes_scene(void) {
    static const struct { int id; const char *vs, *fs; int verts, blend; bool dw, strip; } t[] = {
        { P_INST, "vs_inst", "fs_inst", 1, 0, true, false }, { P_TERRAIN, "vs_terrain", "fs_terrain", 1, 0, true, false },
        { P_DYN, "vs_dyn", "fs_dyn", 2, 0, true, false }, { P_CHUNK, "vs_chunk", "fs_inst", 1, 0, true, false },
        { P_GRASS, "vs_grass", "fs_grass", 0, 0, true, true }, { P_GRASSF, "vs_grass_far", "fs_grass", 0, 0, true, true },
        { P_SKY, "vs_sky", "fs_sky", 0, 0, false, false }, { P_DECAL, "vs_decal", "fs_decal", 0, 1, false, false },
        { P_BLEND, "vs_dyn", "fs_blend", 2, 1, false, false }, { P_PART, "vs_part", "fs_part", 0, 1, false, false },
        { P_WEATHER, "vs_weather", "fs_weather", 0, 1, false, false } };
    for (size_t i = 0; i < ARR(t); i++) {
        if (E.p[t[i].id]) wgpuRenderPipelineRelease(E.p[t[i].id]);
        E.p[t[i].id] = pipe_make((PD){ .pl = E.pls, .m = E.mscene, .vs = t[i].vs, .fs = t[i].fs, .verts = t[i].verts, .out = HDR, .blend = t[i].blend, .depth = true, .dwrite = t[i].dw, .ms = E.msaa, .strip = t[i].strip });
    }
    // The depth reader depends on the sample count.
    if (E.ld) wgpuBindGroupLayoutRelease(E.ld);
    WGPUBindGroupLayoutEntry e = ltex(0, WGPUTextureSampleType_Depth, WGPUTextureViewDimension_2D, E.msaa > 1); E.ld = layout(&e, 1);
    WGPUBindGroupLayout ls[] = { E.l0, E.l1, E.ld }; WGPUPipelineLayoutDescriptor pd = { .bindGroupLayoutCount = 3, .bindGroupLayouts = ls };
    if (E.pld) wgpuPipelineLayoutRelease(E.pld); E.pld = wgpuDeviceCreatePipelineLayout(E.dev, &pd);
    size_t n = sizeof depth_src + 64; char *s = SDL_malloc(n); const char *at = SDL_strstr(depth_src, "DEPTH_T");
    SDL_snprintf(s, n, "%.*s%s%s", (int)(at - depth_src), depth_src, E.msaa > 1 ? "texture_depth_multisampled_2d" : "texture_depth_2d", at + 7);
    WGPUShaderModule m = module(common_src, s, "depth"); SDL_free(s);
    if (E.p[P_DEPTH]) wgpuRenderPipelineRelease(E.p[P_DEPTH]);
    E.p[P_DEPTH] = pipe_make((PD){ .pl = E.pld, .m = m, .vs = "vs_d", .fs = "fs_d", .out = WGPUTextureFormat_R16Float });
    wgpuShaderModuleRelease(m);
}
static void pipes_once(void) {
    WGPUBindGroupLayoutEntry e0[] = {
        lbuf(0, WGPUBufferBindingType_Uniform, false), lbuf(1, WGPUBufferBindingType_ReadOnlyStorage, false), lbuf(2, WGPUBufferBindingType_ReadOnlyStorage, false), lbuf(3, WGPUBufferBindingType_ReadOnlyStorage, false),
        ltex(4, WGPUTextureSampleType_UnfilterableFloat, WGPUTextureViewDimension_2D, false), ltex(5, WGPUTextureSampleType_Float, WGPUTextureViewDimension_2D, false), lsam(6, WGPUSamplerBindingType_Filtering),
        ltex(7, WGPUTextureSampleType_Depth, WGPUTextureViewDimension_2DArray, false), lsam(8, WGPUSamplerBindingType_Comparison), lbuf(9, WGPUBufferBindingType_ReadOnlyStorage, false), lbuf(10, WGPUBufferBindingType_ReadOnlyStorage, false) };
    E.l0 = layout(e0, ARR(e0));
    WGPUBindGroupLayoutEntry e1 = lbuf(0, WGPUBufferBindingType_Uniform, true); E.l1 = layout(&e1, 1);
    WGPUBindGroupLayoutEntry e2[] = { lsam(0, WGPUSamplerBindingType_Filtering), ltex(1, WGPUTextureSampleType_Float, WGPUTextureViewDimension_2D, false), ltex(2, WGPUTextureSampleType_Float, WGPUTextureViewDimension_2D, false), ltex(3, WGPUTextureSampleType_Float, WGPUTextureViewDimension_2D, false), ltex(4, WGPUTextureSampleType_Float, WGPUTextureViewDimension_2D, false) };
    E.l2 = layout(e2, 5);
    WGPUBindGroupLayoutEntry eu[] = { lbuf(0, WGPUBufferBindingType_Uniform, false), lbuf(1, WGPUBufferBindingType_ReadOnlyStorage, false), ltex(2, WGPUTextureSampleType_Float, WGPUTextureViewDimension_2D, false), lsam(3, WGPUSamplerBindingType_Filtering) };
    E.lu = layout(eu, 4);
    WGPUBindGroupLayout ls[] = { E.l0, E.l1, E.l2 };
    E.pls = wgpuDeviceCreatePipelineLayout(E.dev, &(WGPUPipelineLayoutDescriptor){ .bindGroupLayoutCount = 2, .bindGroupLayouts = ls });
    E.plp = wgpuDeviceCreatePipelineLayout(E.dev, &(WGPUPipelineLayoutDescriptor){ .bindGroupLayoutCount = 3, .bindGroupLayouts = ls });
    E.plu = wgpuDeviceCreatePipelineLayout(E.dev, &(WGPUPipelineLayoutDescriptor){ .bindGroupLayoutCount = 1, .bindGroupLayouts = &E.lu });
    E.mscene = module(common_src, scene_src, "scene"); E.mpost = module(common_src, post_src, "post"); E.mui = module("", ui_src, "ui");
    static const struct { int id; const char *vs; int verts; } s[] = { { P_SINST, "vs_inst_shadow", 1 }, { P_STERRAIN, "vs_terrain_shadow", 1 }, { P_SDYN, "vs_dyn_shadow", 2 } };
    for (size_t i = 0; i < 3; i++) E.p[s[i].id] = pipe_make((PD){ .pl = E.pls, .m = E.mscene, .vs = s[i].vs, .verts = s[i].verts, .depth = true, .dwrite = true, .shadow = true });
    static const struct { int id; const char *fs; WGPUTextureFormat f; int blend; } pp[] = {
        { P_AO, "fs_ao", WGPUTextureFormat_R8Unorm, 0 }, { P_AOBLUR, "fs_aoblur", WGPUTextureFormat_R8Unorm, 0 }, { P_DOWN, "fs_down", HDR, 0 }, { P_UP, "fs_up", HDR, 2 }, { P_SHAFT, "fs_shaft", HDR, 0 }, { P_COMP, "fs_comp", WGPUTextureFormat_RGBA8Unorm, 0 } };
    for (size_t i = 0; i < ARR(pp); i++) E.p[pp[i].id] = pipe_make((PD){ .pl = E.plp, .m = E.mpost, .vs = "vs_full", .fs = pp[i].fs, .out = pp[i].f, .blend = pp[i].blend });
    E.p[P_FINAL] = pipe_make((PD){ .pl = E.plp, .m = E.mpost, .vs = "vs_full", .fs = "fs_final", .out = E.fmt });
    E.p[P_UI] = pipe_make((PD){ .pl = E.plu, .m = E.mui, .vs = "vs_ui", .fs = "fs_ui", .out = E.fmt, .blend = 1 });
}

static void targets(void) {
    const WGPUTextureUsage rt = WGPUTextureUsage_RenderAttachment | WGPUTextureUsage_TextureBinding;
    E.rw = SDL_max((uint32_t)(E.w * E.scale + 0.5f), 64u); E.rh = SDL_max((uint32_t)(E.h * E.scale + 0.5f), 64u);
    if (E.msaa > 1) tex_make(&E.color, E.rw, E.rh, 1, E.msaa, HDR, WGPUTextureUsage_RenderAttachment); else tex_free(&E.color);
    tex_make(&E.depth, E.rw, E.rh, 1, E.msaa, DEPTH, rt);
    tex_make(&E.hdr, E.rw, E.rh, 1, 1, HDR, rt);
    tex_make(&E.lin, E.rw / 2, E.rh / 2, 1, 1, WGPUTextureFormat_R16Float, rt);
    tex_make(&E.ao, E.rw / 2, E.rh / 2, 1, 1, WGPUTextureFormat_R8Unorm, rt); tex_make(&E.aob, E.rw / 2, E.rh / 2, 1, 1, WGPUTextureFormat_R8Unorm, rt);
    tex_make(&E.shaft, E.rw / 4, E.rh / 4, 1, 1, HDR, rt);
    tex_make(&E.ldr, E.rw, E.rh, 1, 1, WGPUTextureFormat_RGBA8Unorm, rt);
    if (E.headless) tex_make(&E.out, E.w, E.h, 1, 1, E.fmt, rt | WGPUTextureUsage_CopySrc);
    for (int i = 0; i < BLOOMS; i++) tex_make(&E.bloom[i], E.rw >> (i + 1), E.rh >> (i + 1), 1, 1, HDR, rt);
    WGPUBindGroupEntry d = btex(0, E.depth.v); group(&E.gd, E.ld, &d, 1);
    group4(&E.gao, E.lin.v, 0, 0, 0); group4(&E.gaob, E.ao.v, E.lin.v, 0, 0); group4(&E.gsh, E.lin.v, 0, 0, 0);
    for (int i = 0; i < BLOOMS; i++) { group4(&E.gdown[i], i ? E.bloom[i - 1].v : E.hdr.v, 0, 0, 0); group4(&E.gup[i], E.bloom[i].v, 0, 0, 0); }
    group4(&E.gcomp, E.hdr.v, E.bloom[0].v, E.aob.v, E.shaft.v); group4(&E.gfin, E.ldr.v, 0, 0, 0);
}
static void shadow_maps(void) {
    tex_make(&E.sh, E.shadow, E.shadow, 3, 1, DEPTH, WGPUTextureUsage_RenderAttachment | WGPUTextureUsage_TextureBinding);
    for (uint32_t i = 0; i < 3; i++) {
        if (E.shv[i]) wgpuTextureViewRelease(E.shv[i]);
        WGPUTextureViewDescriptor v = WGPU_TEXTURE_VIEW_DESCRIPTOR_INIT; v.dimension = WGPUTextureViewDimension_2D; v.baseArrayLayer = i; v.arrayLayerCount = 1;
        E.shv[i] = wgpuTextureCreateView(E.sh.t, &v);
    }
    E.g0_dirty = true;
}
static void configure(void) {
    if (E.headless) return;
    WGPUSurfaceConfiguration c = WGPU_SURFACE_CONFIGURATION_INIT;
    c.device = E.dev; c.format = E.fmt; c.usage = WGPUTextureUsage_RenderAttachment; c.width = E.w; c.height = E.h; c.alphaMode = WGPUCompositeAlphaMode_Auto; c.presentMode = WGPUPresentMode_Fifo;
    if (!E.vsync) {
        WGPUSurfaceCapabilities k = {0}; wgpuSurfaceGetCapabilities(E.surf, E.ad, &k);
        for (size_t i = 0; i < k.presentModeCount; i++) if (k.presentModes[i] == WGPUPresentMode_Mailbox && c.presentMode == WGPUPresentMode_Fifo) c.presentMode = WGPUPresentMode_Mailbox;
        for (size_t i = 0; i < k.presentModeCount; i++) if (k.presentModes[i] == WGPUPresentMode_Immediate) c.presentMode = WGPUPresentMode_Immediate;
        wgpuSurfaceCapabilitiesFreeMembers(k);
    }
    wgpuSurfaceConfigure(E.surf, &c); E.configured = true;
}

// ---- opening ----------------------------------------------------------------------------------
static WGPUSurface make_surface(void) {
    SDL_PropertiesID p = SDL_GetWindowProperties(E.win); WGPUSurfaceDescriptor d = {0};
#ifdef _WIN32
    WGPUSurfaceSourceWindowsHWND s = { .chain = { .sType = WGPUSType_SurfaceSourceWindowsHWND }, .hinstance = SDL_GetPointerProperty(p, SDL_PROP_WINDOW_WIN32_INSTANCE_POINTER, NULL), .hwnd = SDL_GetPointerProperty(p, SDL_PROP_WINDOW_WIN32_HWND_POINTER, NULL) };
    d.nextInChain = &s.chain; return wgpuInstanceCreateSurface(E.inst, &d);
#else
    void *wl = SDL_GetPointerProperty(p, SDL_PROP_WINDOW_WAYLAND_DISPLAY_POINTER, NULL);
    if (wl) {
        WGPUSurfaceSourceWaylandSurface s = { .chain = { .sType = WGPUSType_SurfaceSourceWaylandSurface }, .display = wl, .surface = SDL_GetPointerProperty(p, SDL_PROP_WINDOW_WAYLAND_SURFACE_POINTER, NULL) };
        d.nextInChain = &s.chain; return wgpuInstanceCreateSurface(E.inst, &d);
    }
    WGPUSurfaceSourceXlibWindow s = { .chain = { .sType = WGPUSType_SurfaceSourceXlibWindow }, .display = SDL_GetPointerProperty(p, SDL_PROP_WINDOW_X11_DISPLAY_POINTER, NULL), .window = (uint64_t)SDL_GetNumberProperty(p, SDL_PROP_WINDOW_X11_WINDOW_NUMBER, 0) };
    d.nextInChain = &s.chain; return wgpuInstanceCreateSurface(E.inst, &d);
#endif
}
static bool gpu_open(int backend) {
    WGPUBackendType tries[] = { WGPUBackendType_Vulkan, WGPUBackendType_D3D12, WGPUBackendType_Undefined };
    if (backend == 1) tries[1] = WGPUBackendType_Vulkan;
    if (backend == 2) tries[0] = WGPUBackendType_D3D12;
    for (size_t i = 0; i < 3 && !E.dev; i++) {
        E.ad = NULL;
        WGPURequestAdapterOptions o = { .featureLevel = WGPUFeatureLevel_Core, .powerPreference = WGPUPowerPreference_HighPerformance, .backendType = tries[i], .compatibleSurface = E.surf };
        wgpuInstanceRequestAdapter(E.inst, &o, (WGPURequestAdapterCallbackInfo){ .mode = WGPUCallbackMode_AllowSpontaneous, .callback = on_adapter, .userdata1 = &E.ad });
        if (!E.ad) continue;
        WGPULimits lim = WGPU_LIMITS_INIT; wgpuAdapterGetLimits(E.ad, &lim); lim.nextInChain = NULL;
        WGPUFeatureName f[1]; size_t nf = 0; if (wgpuAdapterHasFeature(E.ad, WGPUFeatureName_TimestampQuery)) f[nf++] = WGPUFeatureName_TimestampQuery;
        WGPUDeviceDescriptor d = WGPU_DEVICE_DESCRIPTOR_INIT; d.requiredLimits = &lim; d.requiredFeatures = f; d.requiredFeatureCount = nf;
        d.uncapturedErrorCallbackInfo.callback = on_error; d.deviceLostCallbackInfo.callback = on_lost; d.deviceLostCallbackInfo.mode = WGPUCallbackMode_AllowSpontaneous;
        wgpuAdapterRequestDevice(E.ad, &d, (WGPURequestDeviceCallbackInfo){ .mode = WGPUCallbackMode_AllowSpontaneous, .callback = on_device, .userdata1 = &E.dev });
        E.ts = nf > 0;
    }
    if (!E.dev) { if (!E.err[0]) SDL_strlcpy(E.err, "No graphics device with Vulkan or Direct3D 12 was found.", sizeof E.err); return false; }
    E.err[0] = 0;
    WGPUAdapterInfo in = {0}; wgpuAdapterGetInfo(E.ad, &in);
    SDL_snprintf(E.info, sizeof E.info, "%.*s, %s", (int)in.device.length, in.device.data, in.backendType == WGPUBackendType_Vulkan ? "Vulkan" : in.backendType == WGPUBackendType_D3D12 ? "Direct3D 12" : "other backend");
    wgpuAdapterInfoFreeMembers(in);
    E.q = wgpuDeviceGetQueue(E.dev);
    return true;
}
// flags: 1 headless, 2 vsync, 4 fullscreen, 8 hidden
int32_t eng_open(const uint8_t *title, size_t tn, uint32_t w, uint32_t h, uint32_t flags, uint32_t backend, uint32_t msaa, uint32_t shadow) {
    SDL_snprintf(E.title, sizeof E.title, "%.*s", (int)tn, title);
    E.headless = flags & 1; E.vsync = flags & 2; E.w = w; E.h = h; E.scale = 1.0f; E.msaa = msaa ? msaa : 1; E.shadow = shadow ? shadow : 1024;
    SDL_SetAppMetadata(E.title, "1.0", "io.github.mikkurogue.bloodgrove");
    if (!SDL_Init(E.headless ? 0 : SDL_INIT_VIDEO | SDL_INIT_GAMEPAD)) { SDL_strlcpy(E.err, SDL_GetError(), sizeof E.err); return -1; }
    E.inst = wgpuCreateInstance(NULL);
    if (!E.headless) {
        SDL_WindowFlags wf = SDL_WINDOW_RESIZABLE | SDL_WINDOW_HIGH_PIXEL_DENSITY; if (flags & 4) wf |= SDL_WINDOW_FULLSCREEN; if (flags & 8) wf |= SDL_WINDOW_HIDDEN;
        E.win = SDL_CreateWindow(E.title, (int)w, (int)h, wf); if (!E.win) { SDL_strlcpy(E.err, SDL_GetError(), sizeof E.err); return -2; }
        SDL_SetWindowMinimumSize(E.win, 960, 540);
        E.surf = make_surface();
        int pw, ph; SDL_GetWindowSizeInPixels(E.win, &pw, &ph); E.w = (uint32_t)pw; E.h = (uint32_t)ph;
    }
    if (!gpu_open((int)backend)) return -3;
    E.fmt = WGPUTextureFormat_BGRA8Unorm;
    if (E.surf) {
        WGPUSurfaceCapabilities k = {0}; wgpuSurfaceGetCapabilities(E.surf, E.ad, &k); bool ok = false;
        for (size_t i = 0; i < k.formatCount && !ok; i++) if (k.formats[i] == WGPUTextureFormat_BGRA8Unorm || k.formats[i] == WGPUTextureFormat_RGBA8Unorm) { E.fmt = k.formats[i]; ok = true; }
        wgpuSurfaceCapabilitiesFreeMembers(k);
    }
    pipes_once(); pipes_scene();
    WGPUSamplerDescriptor sd = WGPU_SAMPLER_DESCRIPTOR_INIT; sd.addressModeU = sd.addressModeV = sd.addressModeW = WGPUAddressMode_ClampToEdge; sd.magFilter = sd.minFilter = WGPUFilterMode_Linear; sd.maxAnisotropy = 1;
    E.lin_s = wgpuDeviceCreateSampler(E.dev, &sd); sd.compare = WGPUCompareFunction_LessEqual; E.cmp_s = wgpuDeviceCreateSampler(E.dev, &sd);
    const WGPUTextureUsage tu = WGPUTextureUsage_TextureBinding | WGPUTextureUsage_CopyDst;
    tex_make(&E.white, 1, 1, 1, 1, WGPUTextureFormat_RGBA8Unorm, tu); tex_write(&E.white, 0, 0, 1, 1, 4, 4, (const uint8_t[]){ 255, 255, 255, 255 }, 4);
    tex_make(&E.dummy, 4, 4, 3, 1, DEPTH, WGPUTextureUsage_RenderAttachment | WGPUTextureUsage_TextureBinding);
    tex_make(&E.heights, 2, 2, 1, 1, WGPUTextureFormat_R32Float, tu); tex_make(&E.mask, 4, 4, 1, 1, WGPUTextureFormat_RGBA8Unorm, tu); tex_make(&E.atlas, 4, 4, 1, 1, WGPUTextureFormat_R8Unorm, tu);
    const WGPUBufferUsage st = WGPUBufferUsage_Storage, vx = WGPUBufferUsage_Vertex;
    reserve(&E.frame, FRAME_FLOATS * 4, WGPUBufferUsage_Uniform); reserve(&E.slots, SLOTS * 256, WGPUBufferUsage_Uniform); reserve(&E.uiu, 256, WGPUBufferUsage_Uniform);
    reserve(&E.insts, 4 << 20, st); reserve(&E.lights, 65536, st); reserve(&E.grid, 65536, st); reserve(&E.parts, (uint64_t)PARTS * 64, st); reserve(&E.decals, 65536, st); reserve(&E.uiq, 1 << 20, st);
    reserve(&E.verts, 48 << 20, vx); reserve(&E.idx, 24 << 20, WGPUBufferUsage_Index); reserve(&E.dyno, 1 << 20, vx); reserve(&E.dynb, 1 << 20, vx);
    WGPUBindGroupEntry s1 = bbuf(0, E.slots.b, 64); group(&E.g1, E.l1, &s1, 1);
    shadow_maps(); targets(); configure(); E.gui_dirty = true;
    if (E.ts) {
        WGPUQuerySetDescriptor qd = { .type = WGPUQueryType_Timestamp, .count = 2 }; E.qs = wgpuDeviceCreateQuerySet(E.dev, &qd);
        WGPUBufferDescriptor bd = WGPU_BUFFER_DESCRIPTOR_INIT; bd.size = 16; bd.usage = WGPUBufferUsage_QueryResolve | WGPUBufferUsage_CopySrc; E.qb = wgpuDeviceCreateBuffer(E.dev, &bd);
        bd.usage = WGPUBufferUsage_MapRead | WGPUBufferUsage_CopyDst; E.qr = wgpuDeviceCreateBuffer(E.dev, &bd);
    }
    return E.err[0] ? -4 : 0;
}
static uint32_t put_text(uint8_t *out, size_t n, const char *s) { size_t k = SDL_min(SDL_strlen(s), n); SDL_memcpy(out, s, k); return (uint32_t)k; }
uint32_t eng_error(uint8_t *out, size_t n) { return put_text(out, n, E.err); }
uint32_t eng_info(uint8_t *out, size_t n) { return put_text(out, n, E.info); }
uint32_t eng_alive(void) { return !E.dead; }
void eng_message(const uint8_t *s, size_t n) { char b[1600]; SDL_snprintf(b, sizeof b, "%.*s", (int)n, s); SDL_ShowSimpleMessageBox(SDL_MESSAGEBOX_ERROR, "Bloodgrove", b, NULL); }
uint32_t eng_pref_dir(uint8_t *out, size_t n) { char *p = SDL_GetPrefPath(NULL, "bloodgrove"); if (!p) return 0; uint32_t k = put_text(out, n, p); SDL_free(p); return k; }
uint32_t eng_base_dir(uint8_t *out, size_t n) { const char *p = SDL_GetBasePath(); return p ? put_text(out, n, p) : 0; }
void eng_close(void) { if (E.win) SDL_DestroyWindow(E.win); SDL_Quit(); }
uint64_t eng_now(void) { return SDL_GetTicksNS(); }
void eng_sleep(uint64_t ns) { SDL_DelayPrecise(ns); }

// ---- static data ------------------------------------------------------------------------------
int32_t eng_mesh(int32_t slot, const float *v, size_t vn, const uint32_t *ix, size_t in) {
    // Slots keep their place, so a new realm reuses the terrain's space when it fits.
    if (slot < 0 && E.nmesh >= ARR(E.mesh)) return -1;
    uint32_t id = slot >= 0 ? (uint32_t)slot : E.nmesh; if (id >= ARR(E.mesh)) return -1;
    Mesh m = E.mesh[id]; bool fits = slot >= 0 && slot < (int32_t)E.nmesh && m.count == in;
    if (!fits) { m = (Mesh){ E.nvert, E.nidx, (uint32_t)in }; E.nvert += (uint32_t)(vn / 8); E.nidx += (uint32_t)in; }
    if ((uint64_t)E.nvert * 32 > E.verts.cap || (uint64_t)E.nidx * 4 > E.idx.cap) { SDL_strlcpy(E.err, "mesh memory is full", sizeof E.err); return -1; }
    wgpuQueueWriteBuffer(E.q, E.verts.b, (uint64_t)m.base * 32, v, vn * 4); wgpuQueueWriteBuffer(E.q, E.idx.b, (uint64_t)m.first * 4, ix, in * 4);
    E.mesh[id] = m; if (id >= E.nmesh) E.nmesh = id + 1;
    return (int32_t)id;
}
static const uint8_t models[] = {
#embed "models.pack"
};
// Unpacks what tools/models.py sculpted: a corner is 3 x u16 place, 3 x i8 normal, material, 3 x 7 bit colour.
// The second spare float of a vertex carries colour and material as one whole number.
int32_t eng_models(int32_t first) {
    const uint8_t *p = models, *end = models + sizeof models; uint32_t n; SDL_memcpy(&n, p, 4); p += 4;
    float *v = SDL_malloc(65536 * 32); uint32_t *ix = SDL_malloc(1 << 20); int32_t ok = v && ix ? (int32_t)n : -1;
    for (uint32_t m = 0; m < n && ok > 0; m++) {
        struct { uint32_t nv, ni; float lo[3], sc; } h; SDL_memcpy(&h, p, sizeof h); p += sizeof h;
        if (h.nv > 65536 || h.ni > (1 << 18) || p + (size_t)h.nv * 14 + (size_t)h.ni * 2 > end) { ok = -1; break; }
        for (uint32_t i = 0; i < h.nv; i++, p += 14) {
            uint16_t q[3]; SDL_memcpy(q, p, 6); float *o = v + i * 8;
            for (int k = 0; k < 3; k++) { o[k] = h.lo[k] + q[k] * h.sc; o[3 + k] = (float)(int8_t)p[6 + k] / 127.0f; }
            o[6] = 1.0f; o[7] = (float)((uint32_t)p[9] << 21 | (uint32_t)p[10] << 14 | (uint32_t)p[11] << 7 | (p[12] ? p[12] : 1u));
        }
        for (uint32_t i = 0; i < h.ni; i++, p += 2) { uint16_t q; SDL_memcpy(&q, p, 2); ix[i] = q; }
        if (eng_mesh(first + (int32_t)m, v, (size_t)h.nv * 8, ix, h.ni) < 0) ok = -1;
    }
    SDL_free(v); SDL_free(ix); return ok;
}
void eng_heights(const float *h, size_t n, uint32_t side) {
    if ((size_t)side * side > n) return;
    if (E.heights_n != side) { tex_make(&E.heights, side, side, 1, 1, WGPUTextureFormat_R32Float, WGPUTextureUsage_TextureBinding | WGPUTextureUsage_CopyDst); E.heights_n = side; E.g0_dirty = true; }
    tex_write(&E.heights, 0, 0, side, side, 4, side * 4, (const uint8_t *)h, (size_t)side * side * 4);
}
void eng_mask(const uint8_t *m, size_t n, uint32_t side, uint32_t y0, uint32_t rows) {
    if ((size_t)side * side * 4 > n || y0 + rows > side || !rows) return;
    if (E.mask_n != side) { tex_make(&E.mask, side, side, 1, 1, WGPUTextureFormat_RGBA8Unorm, WGPUTextureUsage_TextureBinding | WGPUTextureUsage_CopyDst); E.mask_n = side; E.g0_dirty = true; y0 = 0; rows = side; }
    tex_write(&E.mask, 0, y0, side, rows, 4, side * 4, m + (size_t)y0 * side * 4, (size_t)rows * side * 4);
}
void eng_atlas(const uint8_t *px, size_t n, uint32_t w, uint32_t h) {
    if ((size_t)w * h > n) return;
    tex_make(&E.atlas, w, h, 1, 1, WGPUTextureFormat_R8Unorm, WGPUTextureUsage_TextureBinding | WGPUTextureUsage_CopyDst); tex_write(&E.atlas, 0, 0, w, h, 1, w, px, (size_t)w * h); E.gui_dirty = true;
}
static const uint8_t font0[] = {
#embed "fonts/GermaniaOne-Regular.ttf"
};
static const uint8_t font1[] = {
#embed "fonts/AlegreyaSans-Medium.ttf"
};
static const uint8_t font2[] = {
#embed "fonts/AlegreyaSans-ExtraBold.ttf"
};
// Draws the letters of all three faces into one distance field atlas.
// Eight floats a letter from the space on: atlas x y w h in pixels, then left, top, scale of a pixel and advance in ems.
int32_t eng_fonts(float *out, size_t n) {
    const uint8_t *f[] = { font0, font1, font2 }; const int W = 1536, H = 1536, PAD = 10; const float PX = 72.0f; int x = 1, y = 1, row = 0;
    if (n < 3 * 95 * 8) return -1;
    uint8_t *px = SDL_calloc(1, (size_t)W * H);
    for (int k = 0; k < 3; k++) {
        stbtt_fontinfo fi; if (!stbtt_InitFont(&fi, f[k], 0)) { SDL_free(px); return -2; }
        float s = stbtt_ScaleForMappingEmToPixels(&fi, PX);
        for (int c = 0; c < 95; c++) {
            float *o = out + (k * 95 + c) * 8; int w = 0, h = 0, ox = 0, oy = 0, adv, lsb; uint8_t *g = stbtt_GetCodepointSDF(&fi, s, c + 32, PAD, 128, 128.0f / PAD, &w, &h, &ox, &oy);
            stbtt_GetCodepointHMetrics(&fi, c + 32, &adv, &lsb);
            if (g) {
                if (x + w + 1 > W) { x = 1; y += row + 1; row = 0; } if (y + h + 1 > H) { stbtt_FreeSDF(g, NULL); SDL_free(px); return -3; }
                for (int j = 0; j < h; j++) SDL_memcpy(px + (size_t)(y + j) * W + x, g + (size_t)j * w, (size_t)w);
                stbtt_FreeSDF(g, NULL);
            }
            o[0] = (float)x; o[1] = (float)y; o[2] = (float)w; o[3] = (float)h; o[4] = ox / PX; o[5] = oy / PX; o[6] = 1.0f / PX; o[7] = adv * s / PX;
            if (g) { x += w + 1; row = SDL_max(row, h); }
        }
    }
    eng_atlas(px, (size_t)W * H, (uint32_t)W, (uint32_t)H); SDL_free(px); return 0;
}
// New particles go into a ring; the shader works out where each one is from its age.
void eng_emit(const float *p, size_t n, uint32_t chunks) {
    uint32_t c = (uint32_t)(n / 16), base = chunks ? PARTS - CHUNKS : 0, size = chunks ? CHUNKS : PARTS - CHUNKS, *at = chunks ? &E.chunk_at : &E.part_at;
    while (c) { uint32_t k = SDL_min(c, size - *at); wgpuQueueWriteBuffer(E.q, E.parts.b, (uint64_t)(base + *at) * 64, p, (uint64_t)k * 64); *at = (*at + k) % size; p += (size_t)k * 16; c -= k; }
}
void eng_clear_parts(void) { void *z = SDL_calloc(PARTS, 64); wgpuQueueWriteBuffer(E.q, E.parts.b, 0, z, (size_t)PARTS * 64); SDL_free(z); }

// ---- settings and window ----------------------------------------------------------------------
void eng_quality(uint32_t msaa, uint32_t shadow, float scale, uint32_t vsync) {
    bool m = msaa != E.msaa; if (m) { E.msaa = msaa; pipes_scene(); }
    if (shadow != E.shadow) { E.shadow = shadow; shadow_maps(); }
    if (m || scale != E.scale) { E.scale = scale; targets(); }
    if ((bool)vsync != E.vsync) { E.vsync = vsync; configure(); }
}
void eng_window(uint32_t mode, uint32_t w, uint32_t h) { // 0 windowed, 1 borderless, 2 fullscreen
    if (!E.win) return;
    if (mode == 0) { SDL_SetWindowFullscreen(E.win, false); SDL_SyncWindow(E.win); if (w && h) { SDL_SetWindowSize(E.win, (int)w, (int)h); SDL_SetWindowPosition(E.win, SDL_WINDOWPOS_CENTERED, SDL_WINDOWPOS_CENTERED); } }
    else {
        SDL_DisplayMode dm; bool ex = mode == 2 && SDL_GetClosestFullscreenDisplayMode(SDL_GetDisplayForWindow(E.win), (int)w, (int)h, 0.0f, true, &dm);
        SDL_SetWindowFullscreenMode(E.win, ex ? &dm : NULL); SDL_SetWindowFullscreen(E.win, true);
    }
    SDL_SyncWindow(E.win);
}
void eng_mouse_lock(uint32_t on) { if (E.win) { SDL_SetWindowRelativeMouseMode(E.win, on); float x, y; SDL_GetRelativeMouseState(&x, &y); } }
void eng_text_input(uint32_t on) { if (E.win) { if (on) SDL_StartTextInput(E.win); else SDL_StopTextInput(E.win); } }
void eng_rumble(float lo, float hi, uint32_t ms) { if (E.pad) SDL_RumbleGamepad(E.pad, (Uint16)(SDL_clamp(lo, 0.0f, 1.0f) * 65535.0f), (Uint16)(SDL_clamp(hi, 0.0f, 1.0f) * 65535.0f), ms); }
void eng_size(float *out, size_t n) {
    if (n < 4) return; out[0] = (float)E.w; out[1] = (float)E.h; out[2] = E.win ? SDL_GetWindowDisplayScale(E.win) : 1.0f; out[3] = 60.0f;
    const SDL_DisplayMode *m = E.win ? SDL_GetCurrentDisplayMode(SDL_GetDisplayForWindow(E.win)) : NULL; if (m && m->refresh_rate > 1.0f) out[3] = m->refresh_rate;
}
// Events as rows of four floats: kind, code, x, y.
// 1 quit, 2 key down, 3 key up, 4 mouse move, 5 mouse down, 6 mouse up, 7 wheel, 8 text, 9 focus, 10 pad down, 11 pad up, 12 pad axis, 13 pad present, 14 mouse position
uint32_t eng_poll(float *o, size_t n) {
    uint32_t c = 0; SDL_Event e;
#define PUT(a, b, x, y) do { if ((c + 1) * 4 <= n) { o[c * 4] = (a); o[c * 4 + 1] = (float)(b); o[c * 4 + 2] = (float)(x); o[c * 4 + 3] = (float)(y); c++; } } while (0)
    if (E.headless) return 0;
    while ((c + 8) * 4 <= n && SDL_PollEvent(&e)) switch (e.type) {
        case SDL_EVENT_QUIT: PUT(1, 0, 0, 0); break;
        case SDL_EVENT_KEY_DOWN: PUT(2, e.key.scancode, e.key.repeat, 0); break;
        case SDL_EVENT_KEY_UP: PUT(3, e.key.scancode, 0, 0); break;
        case SDL_EVENT_MOUSE_MOTION: { float s = SDL_GetWindowPixelDensity(E.win); PUT(4, 0, e.motion.xrel, e.motion.yrel); PUT(14, 0, e.motion.x * s, e.motion.y * s); break; }
        case SDL_EVENT_MOUSE_BUTTON_DOWN: PUT(5, e.button.button, 0, 0); break;
        case SDL_EVENT_MOUSE_BUTTON_UP: PUT(6, e.button.button, 0, 0); break;
        case SDL_EVENT_MOUSE_WHEEL: PUT(7, 0, e.wheel.x, e.wheel.y); break;
        case SDL_EVENT_TEXT_INPUT: for (const char *t = e.text.text; *t && (c + 1) * 4 <= n; t++) if ((unsigned char)*t < 128) PUT(8, *t, 0, 0); break;
        case SDL_EVENT_WINDOW_FOCUS_GAINED: PUT(9, 1, 0, 0); break;
        case SDL_EVENT_WINDOW_FOCUS_LOST: PUT(9, 0, 0, 0); break;
        case SDL_EVENT_GAMEPAD_ADDED: if (!E.pad) { E.pad = SDL_OpenGamepad(e.gdevice.which); PUT(13, E.pad != NULL, 0, 0); } break;
        case SDL_EVENT_GAMEPAD_REMOVED: if (E.pad && SDL_GetGamepadID(E.pad) == e.gdevice.which) { SDL_CloseGamepad(E.pad); E.pad = NULL; PUT(13, 0, 0, 0); } break;
        case SDL_EVENT_GAMEPAD_BUTTON_DOWN: PUT(10, e.gbutton.button, 0, 0); break;
        case SDL_EVENT_GAMEPAD_BUTTON_UP: PUT(11, e.gbutton.button, 0, 0); break;
        case SDL_EVENT_GAMEPAD_AXIS_MOTION: PUT(12, e.gaxis.axis, e.gaxis.value / 32767.0f, 0); break;
        default: break;
    }
    int w, h; SDL_GetWindowSizeInPixels(E.win, &w, &h);
    if (w > 0 && h > 0 && ((uint32_t)w != E.w || (uint32_t)h != E.h)) { E.w = (uint32_t)w; E.h = (uint32_t)h; targets(); configure(); }
    return c;
#undef PUT
}
uint32_t eng_key_name(uint32_t sc, uint8_t *out, size_t n) { return put_text(out, n, SDL_GetKeyName(SDL_GetKeyFromScancode((SDL_Scancode)sc, SDL_KMOD_NONE, false))); }

// ---- the frame --------------------------------------------------------------------------------
static uint32_t slot_n; static uint8_t slot_data[SLOTS * 256];
static uint32_t slot(const float *p, size_t n) { uint32_t at = SDL_min(slot_n, SLOTS - 1u) * 256; slot_n++; SDL_memcpy(slot_data + at, p, n * 4); return at; }
static WGPURenderPassEncoder pass(WGPUCommandEncoder ce, WGPUTextureView v, WGPUTextureView resolve, WGPULoadOp load, WGPUTextureView dv, bool dclear, float dval, int stamp) {
    WGPURenderPassColorAttachment c = WGPU_RENDER_PASS_COLOR_ATTACHMENT_INIT; c.view = v; c.resolveTarget = resolve; c.loadOp = load; c.storeOp = resolve ? WGPUStoreOp_Discard : WGPUStoreOp_Store; c.clearValue = (WGPUColor){ 0, 0, 0, 0 };
    WGPURenderPassDepthStencilAttachment d = {0}; d.view = dv; d.depthLoadOp = dclear ? WGPULoadOp_Clear : WGPULoadOp_Load; d.depthStoreOp = WGPUStoreOp_Store; d.depthClearValue = dval;
    WGPUPassTimestampWrites tw = { .querySet = E.qs, .beginningOfPassWriteIndex = stamp == 1 ? 0 : WGPU_QUERY_SET_INDEX_UNDEFINED, .endOfPassWriteIndex = stamp == 2 ? 1 : WGPU_QUERY_SET_INDEX_UNDEFINED };
    WGPURenderPassDescriptor r = { .colorAttachmentCount = v ? 1 : 0, .colorAttachments = &c, .depthStencilAttachment = dv ? &d : NULL, .timestampWrites = stamp && E.qs ? &tw : NULL };
    return wgpuCommandEncoderBeginRenderPass(ce, &r);
}
static void done(WGPURenderPassEncoder r) { wgpuRenderPassEncoderEnd(r); wgpuRenderPassEncoderRelease(r); }
static void full(WGPUCommandEncoder ce, int p, WGPUTextureView out, WGPUBindGroup g, WGPULoadOp load, float a, float b, float c, float d) {
    uint32_t off = slot((const float[]){ a, b, c, d, 0, 0, 0, 0 }, 8); WGPURenderPassEncoder r = pass(ce, out, NULL, load, NULL, false, 0, 0);
    wgpuRenderPassEncoderSetPipeline(r, E.p[p]); wgpuRenderPassEncoderSetBindGroup(r, 0, E.g0, 0, NULL); wgpuRenderPassEncoderSetBindGroup(r, 1, E.g1, 1, &off); wgpuRenderPassEncoderSetBindGroup(r, 2, g, 0, NULL);
    wgpuRenderPassEncoderDraw(r, 3, 1, 0, 0); done(r);
}
static void draws(WGPURenderPassEncoder r, const uint32_t *d, size_t dn, uint32_t bit, int pi, int pt) {
    int cur = -1;
    for (size_t i = 0; i + 4 <= dn; i += 4) {
        if (!(d[i + 3] & bit) || d[i] >= E.nmesh || !d[i + 2]) continue;
        int want = d[i + 3] & 16 ? pt : pi; if (want != cur) { wgpuRenderPassEncoderSetPipeline(r, E.p[want]); cur = want; }
        Mesh m = E.mesh[d[i]]; wgpuRenderPassEncoderDrawIndexed(r, m.count, d[i + 2], m.first, (int32_t)m.base, d[i + 1]);
    }
}
static void on_map(WGPUMapAsyncStatus s, WGPUStringView m, void *a, void *b) { (void)m; (void)b; *(int *)a = s == WGPUMapAsyncStatus_Success ? 2 : 3; }

// draws: rows of mesh, first instance, count, bits (1 main, 2 4 8 shadow cascades, 16 terrain).
// opt: grass 0..1, far grass 0..1, weather count, sun screen x, y, shaft strength
int32_t eng_frame(const float *fr, size_t frn, const void *in, size_t inn, const uint32_t *dr, size_t drn, const float *dy, size_t dyn, const float *bl, size_t bln, const float *de, size_t den,
                  const float *li, size_t lin, const uint32_t *gr, size_t grn, const float *ui, size_t uin, const float *opt, size_t optn) {
    if (E.dead || frn < FRAME_FLOATS || optn < 6) return -1;
    WGPUSurfaceTexture st = {0}; WGPUTextureView outv = E.out.v;
    if (!E.headless) {
        if (SDL_GetWindowFlags(E.win) & SDL_WINDOW_MINIMIZED) { SDL_Delay(16); return 1; }
        wgpuSurfaceGetCurrentTexture(E.surf, &st);
        if (st.status != WGPUSurfaceGetCurrentTextureStatus_SuccessOptimal && st.status != WGPUSurfaceGetCurrentTextureStatus_SuccessSuboptimal) { if (st.texture) wgpuTextureRelease(st.texture); configure(); return 1; }
        outv = wgpuTextureCreateView(st.texture, NULL);
    }
    const WGPUBufferUsage sb = WGPUBufferUsage_Storage;
    E.g0_dirty |= (int)reserve(&E.insts, inn * 80, sb) | (int)reserve(&E.lights, lin * 4, sb) | (int)reserve(&E.grid, grn * 4, sb) | (int)reserve(&E.decals, den * 4, sb);
    reserve(&E.dyno, dyn * 4, WGPUBufferUsage_Vertex); reserve(&E.dynb, bln * 4, WGPUBufferUsage_Vertex); E.gui_dirty |= reserve(&E.uiq, uin * 4, sb);
    upload(&E.frame, fr, FRAME_FLOATS * 4); upload(&E.insts, in, inn * 80); upload(&E.lights, li, lin * 4); upload(&E.grid, gr, grn * 4); upload(&E.decals, de, den * 4); upload(&E.dyno, dy, dyn * 4); upload(&E.dynb, bl, bln * 4); upload(&E.uiq, ui, uin * 4);
    if (E.g0_dirty) {
        WGPUBindGroupEntry e[] = { bbuf(0, E.frame.b, FRAME_FLOATS * 4), bbuf(1, E.insts.b, E.insts.cap), bbuf(2, E.lights.b, E.lights.cap), bbuf(3, E.grid.b, E.grid.cap), btex(4, E.heights.v), btex(5, E.mask.v), bsam(6, E.lin_s), btex(7, E.sh.v), bsam(8, E.cmp_s), bbuf(9, E.parts.b, E.parts.cap), bbuf(10, E.decals.b, E.decals.cap) };
        group(&E.g0, E.l0, e, ARR(e)); e[7] = btex(7, E.dummy.v); group(&E.g0s, E.l0, e, ARR(e)); E.g0_dirty = false;
    }
    if (E.gui_dirty) { WGPUBindGroupEntry e[] = { bbuf(0, E.uiu.b, 16), bbuf(1, E.uiq.b, E.uiq.cap), btex(2, E.atlas.v), bsam(3, E.lin_s) }; group(&E.gui, E.lu, e, 4); E.gui_dirty = false; }
    float ur[4] = { (float)E.w, (float)E.h, 1.0f / E.w, 1.0f / E.h }; upload(&E.uiu, ur, 16);
    slot_n = 0; WGPUCommandEncoder ce = wgpuDeviceCreateCommandEncoder(E.dev, NULL); uint32_t dyv = (uint32_t)(dyn / 12), blv = (uint32_t)(bln / 12);
    for (uint32_t c = 0; c < 3; c++) {
        uint32_t off = slot(fr + 16 + c * 16, 16); WGPURenderPassEncoder r = pass(ce, NULL, NULL, 0, E.shv[c], true, 1.0f, c == 0 ? 1 : 0);
        wgpuRenderPassEncoderSetBindGroup(r, 0, E.g0s, 0, NULL); wgpuRenderPassEncoderSetBindGroup(r, 1, E.g1, 1, &off);
        wgpuRenderPassEncoderSetVertexBuffer(r, 0, E.verts.b, 0, E.verts.cap); wgpuRenderPassEncoderSetIndexBuffer(r, E.idx.b, WGPUIndexFormat_Uint32, 0, E.idx.cap);
        draws(r, dr, drn, 2u << c, P_SINST, P_STERRAIN);
        if (dyv && c < 2) { wgpuRenderPassEncoderSetPipeline(r, E.p[P_SDYN]); wgpuRenderPassEncoderSetVertexBuffer(r, 0, E.dyno.b, 0, E.dyno.cap); wgpuRenderPassEncoderDraw(r, dyv, 1, 0, 0); }
        done(r);
    }
    {
        uint32_t off = slot(fr, 16); bool ms = E.msaa > 1;
        WGPURenderPassEncoder r = pass(ce, ms ? E.color.v : E.hdr.v, ms ? E.hdr.v : NULL, WGPULoadOp_Clear, E.depth.v, true, 0.0f, 0);
        wgpuRenderPassEncoderSetBindGroup(r, 0, E.g0, 0, NULL); wgpuRenderPassEncoderSetBindGroup(r, 1, E.g1, 1, &off);
        wgpuRenderPassEncoderSetVertexBuffer(r, 0, E.verts.b, 0, E.verts.cap); wgpuRenderPassEncoderSetIndexBuffer(r, E.idx.b, WGPUIndexFormat_Uint32, 0, E.idx.cap);
        draws(r, dr, drn, 1, P_INST, P_TERRAIN);
        if (E.nmesh) { wgpuRenderPassEncoderSetPipeline(r, E.p[P_CHUNK]); Mesh m = E.mesh[0]; wgpuRenderPassEncoderDrawIndexed(r, m.count, CHUNKS, m.first, (int32_t)m.base, PARTS - CHUNKS); }
        if (dyv) { wgpuRenderPassEncoderSetPipeline(r, E.p[P_DYN]); wgpuRenderPassEncoderSetVertexBuffer(r, 0, E.dyno.b, 0, E.dyno.cap); wgpuRenderPassEncoderDraw(r, dyv, 1, 0, 0); }
        if (opt[0] > 0) { wgpuRenderPassEncoderSetPipeline(r, E.p[P_GRASS]); wgpuRenderPassEncoderDraw(r, 7, 90000, 0, 0); }
        if (opt[1] > 0) { wgpuRenderPassEncoderSetPipeline(r, E.p[P_GRASSF]); wgpuRenderPassEncoderDraw(r, 7, 48400, 0, 0); }
        wgpuRenderPassEncoderSetPipeline(r, E.p[P_SKY]); wgpuRenderPassEncoderDraw(r, 3, 1, 0, 0);
        if (den) { wgpuRenderPassEncoderSetPipeline(r, E.p[P_DECAL]); wgpuRenderPassEncoderDraw(r, 14 * 14 * 6, (uint32_t)(den / 12), 0, 0); }
        if (blv) { wgpuRenderPassEncoderSetPipeline(r, E.p[P_BLEND]); wgpuRenderPassEncoderSetVertexBuffer(r, 0, E.dynb.b, 0, E.dynb.cap); wgpuRenderPassEncoderDraw(r, blv, 1, 0, 0); }
        wgpuRenderPassEncoderSetPipeline(r, E.p[P_PART]); wgpuRenderPassEncoderDraw(r, 6, PARTS - CHUNKS, 0, 0);
        if (opt[2] > 0) { wgpuRenderPassEncoderSetPipeline(r, E.p[P_WEATHER]); wgpuRenderPassEncoderDraw(r, 6, (uint32_t)opt[2], 0, 0); }
        done(r);
    }
    full(ce, P_DEPTH, E.lin.v, E.gd, WGPULoadOp_Clear, 0, 0, 0, 0);
    full(ce, P_AO, E.ao.v, E.gao, WGPULoadOp_Clear, 1.0f / E.lin.w, 1.0f / E.lin.h, 0, 0);
    full(ce, P_AOBLUR, E.aob.v, E.gaob, WGPULoadOp_Clear, 1.0f / E.lin.w, 1.0f / E.lin.h, 0, 0);
    full(ce, P_SHAFT, E.shaft.v, E.gsh, WGPULoadOp_Clear, opt[3], opt[4], opt[5], 0);
    for (int i = 0; i < BLOOMS; i++) { Tex *s = i ? &E.bloom[i - 1] : &E.hdr; full(ce, P_DOWN, E.bloom[i].v, E.gdown[i], WGPULoadOp_Clear, 1.0f / s->w, 1.0f / s->h, i ? 0.0f : 1.05f, 0); }
    for (int i = BLOOMS - 1; i > 0; i--) full(ce, P_UP, E.bloom[i - 1].v, E.gup[i], WGPULoadOp_Load, 1.0f / E.bloom[i].w, 1.0f / E.bloom[i].h, 0, 0);
    full(ce, P_COMP, E.ldr.v, E.gcomp, WGPULoadOp_Clear, 0, 0, 0, 0);
    full(ce, P_FINAL, outv, E.gfin, WGPULoadOp_Clear, 1.0f / E.rw, 1.0f / E.rh, 0, 0);
    {
        WGPURenderPassEncoder r = pass(ce, outv, NULL, WGPULoadOp_Load, NULL, false, 0, 2);
        if (uin) { wgpuRenderPassEncoderSetPipeline(r, E.p[P_UI]); wgpuRenderPassEncoderSetBindGroup(r, 0, E.gui, 0, NULL); wgpuRenderPassEncoderDraw(r, 6, (uint32_t)(uin / 24), 0, 0); }
        done(r);
    }
    upload(&E.slots, slot_data, SLOTS * 256);
    bool q = E.qs && E.qstate == 0; if (q) { wgpuCommandEncoderResolveQuerySet(ce, E.qs, 0, 2, E.qb, 0); wgpuCommandEncoderCopyBufferToBuffer(ce, E.qb, 0, E.qr, 0, 16); }
    WGPUCommandBuffer cb = wgpuCommandEncoderFinish(ce, NULL); wgpuQueueSubmit(E.q, 1, &cb); wgpuCommandBufferRelease(cb); wgpuCommandEncoderRelease(ce);
    if (q) { E.qstate = 1; wgpuBufferMapAsync(E.qr, WGPUMapMode_Read, 0, 16, (WGPUBufferMapCallbackInfo){ .mode = WGPUCallbackMode_AllowSpontaneous, .callback = on_map, .userdata1 = &E.qstate }); }
    if (!E.headless) { wgpuSurfacePresent(E.surf); wgpuTextureViewRelease(outv); wgpuTextureRelease(st.texture); }
    wgpuDevicePoll(E.dev, false, NULL);
    if (E.qstate == 2) { const uint64_t *t = wgpuBufferGetConstMappedRange(E.qr, 0, 16); if (t && t[1] > t[0]) E.gpu_ns = (uint64_t)((double)(t[1] - t[0]) * wgpuQueueGetTimestampPeriod(E.q)); wgpuBufferUnmap(E.qr); E.qstate = 0; } else if (E.qstate == 3) E.qstate = 0;
    return E.err[0] ? -2 : 0;
}
uint64_t eng_gpu_ns(void) { return E.gpu_ns; }
void eng_wait(void) { wgpuDevicePoll(E.dev, true, NULL); }

// Saves the last headless frame as a PNG.
int32_t eng_shot(const uint8_t *path, size_t pn) {
    if (!E.headless) return -1;
    uint32_t stride = (E.w * 4 + 255) & ~255u; uint64_t size = (uint64_t)stride * E.h; char p[1024]; SDL_snprintf(p, sizeof p, "%.*s", (int)pn, path);
    WGPUBufferDescriptor bd = WGPU_BUFFER_DESCRIPTOR_INIT; bd.size = size; bd.usage = WGPUBufferUsage_MapRead | WGPUBufferUsage_CopyDst; WGPUBuffer b = wgpuDeviceCreateBuffer(E.dev, &bd);
    WGPUCommandEncoder ce = wgpuDeviceCreateCommandEncoder(E.dev, NULL); WGPUTexelCopyTextureInfo s = WGPU_TEXEL_COPY_TEXTURE_INFO_INIT; s.texture = E.out.t;
    WGPUTexelCopyBufferInfo d = { .layout = { .bytesPerRow = stride, .rowsPerImage = E.h }, .buffer = b }; WGPUExtent3D x = { E.w, E.h, 1 };
    wgpuCommandEncoderCopyTextureToBuffer(ce, &s, &d, &x); WGPUCommandBuffer cb = wgpuCommandEncoderFinish(ce, NULL); wgpuQueueSubmit(E.q, 1, &cb); wgpuCommandBufferRelease(cb); wgpuCommandEncoderRelease(ce);
    int state = 0; wgpuBufferMapAsync(b, WGPUMapMode_Read, 0, size, (WGPUBufferMapCallbackInfo){ .mode = WGPUCallbackMode_AllowSpontaneous, .callback = on_map, .userdata1 = &state });
    while (!state) wgpuDevicePoll(E.dev, true, NULL);
    int32_t rc = -2;
    if (state == 2) {
        // A path ending in .bgra collects bare frames one after the other, for a film.
        size_t len = SDL_strlen(p); static SDL_IOStream *film; const uint8_t *px = wgpuBufferGetConstMappedRange(b, 0, size);
        if (len > 5 && !SDL_strcmp(p + len - 5, ".bgra")) {
            if (!film) film = SDL_IOFromFile(p, "wb");
            rc = film ? 0 : -3; for (uint32_t y = 0; y < E.h && !rc; y++) if (SDL_WriteIO(film, px + (size_t)y * stride, E.w * 4) != E.w * 4) rc = -3;
            wgpuBufferUnmap(b); wgpuBufferRelease(b); return rc;
        }
        SDL_Surface *f = SDL_CreateSurfaceFrom((int)E.w, (int)E.h, SDL_PIXELFORMAT_BGRX32, (void *)wgpuBufferGetConstMappedRange(b, 0, size), (int)stride);
        if (f) { SDL_Surface *g = SDL_ConvertSurface(f, SDL_PIXELFORMAT_RGB24); rc = g && SDL_SavePNG(g, p) ? 0 : -3; if (rc) SDL_strlcpy(E.err, SDL_GetError(), sizeof E.err); SDL_DestroySurface(g); SDL_DestroySurface(f); }
        wgpuBufferUnmap(b);
    }
    wgpuBufferRelease(b); return rc;
}

// ---- sound ------------------------------------------------------------------------------------
// Sounds are loaded as 16 bit samples; voices have a gain, a pan and a speed. What plays is decided in Blood.
#define VOICES 72
#define SOUNDS 512
#define RATE 48000
typedef struct { int16_t *p; uint32_t n, ch, rate; } Sound;
typedef struct { uint32_t id, snd; bool on, loop, stop; double at, step; float gl, gr, tl, tr, k; } Voice;
static struct { SDL_AudioStream *s; Sound snd[SOUNDS]; Voice v[VOICES]; uint32_t next; float master, tmaster, cut, tcut, lp[4]; } A;

static void mix(float *out, uint32_t frames) {
    SDL_memset(out, 0, (size_t)frames * 8);
    for (int i = 0; i < VOICES; i++) {
        Voice *v = &A.v[i]; if (!v->on) continue; const Sound *s = &A.snd[v->snd];
        for (uint32_t f = 0; f < frames; f++) {
            uint32_t a = (uint32_t)v->at; if (a >= s->n) { if (!v->loop) { v->on = false; break; } v->at -= s->n; a = (uint32_t)v->at; if (a >= s->n) { v->on = false; break; } }
            uint32_t b = a + 1 < s->n ? a + 1 : v->loop ? 0 : a; float t = (float)(v->at - a), l, r;
            if (s->ch == 2) { l = s->p[a * 2] * (1 - t) + s->p[b * 2] * t; r = s->p[a * 2 + 1] * (1 - t) + s->p[b * 2 + 1] * t; } else l = r = s->p[a] * (1 - t) + s->p[b] * t;
            v->gl += (v->tl - v->gl) * v->k; v->gr += (v->tr - v->gr) * v->k; out[f * 2] += l * v->gl; out[f * 2 + 1] += r * v->gr; v->at += v->step;
        }
        if (v->stop && v->gl + v->gr < 0.0005f) v->on = false;
    }
    for (uint32_t f = 0; f < frames; f++) {
        A.master += (A.tmaster - A.master) * 0.0008f; A.cut += (A.tcut - A.cut) * 0.0006f;
        for (int c = 0; c < 2; c++) {
            float x = out[f * 2 + c] * A.master / 32768.0f, *z = &A.lp[c * 2]; z[0] += (x - z[0]) * A.cut; z[1] += (z[0] - z[1]) * A.cut; x = A.cut > 0.98f ? x : z[1];
            float m = SDL_fabsf(x); if (m > 0.7f) x = SDL_copysignf(0.7f + 0.3f * (1.0f - SDL_expf(-(m - 0.7f) / 0.3f)), x); // soft ceiling
            out[f * 2 + c] = x;
        }
    }
}
static void SDLCALL feed(void *u, SDL_AudioStream *s, int need, int total) {
    (void)u; (void)total; static float b[2048]; while (need > 0) { uint32_t f = (uint32_t)SDL_min(need / 8 + 1, 1024); mix(b, f); SDL_PutAudioStreamData(s, b, (int)f * 8); need -= (int)f * 8; }
}
static void lock(void) { if (A.s) SDL_LockAudioStream(A.s); }
static void unlock(void) { if (A.s) SDL_UnlockAudioStream(A.s); }
int32_t eng_audio(uint32_t device) {
    A.master = A.tmaster = 1; A.cut = A.tcut = 1; A.next = 1; if (!device) return 0;
    if (!SDL_InitSubSystem(SDL_INIT_AUDIO)) return -1;
    SDL_AudioSpec sp = { SDL_AUDIO_F32, 2, RATE }; A.s = SDL_OpenAudioDeviceStream(SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK, &sp, feed, NULL); if (!A.s) return -2;
    SDL_ResumeAudioStreamDevice(A.s); return 0;
}
void eng_sound(uint32_t id, const int16_t *p, size_t n, uint32_t ch, uint32_t rate) {
    if (id >= SOUNDS || !ch || !n) return; int16_t *c = SDL_malloc(n * 2); SDL_memcpy(c, p, n * 2);
    lock(); for (int i = 0; i < VOICES; i++) if (A.v[i].snd == id) A.v[i].on = false; SDL_free(A.snd[id].p); A.snd[id] = (Sound){ c, (uint32_t)(n / ch), ch, rate }; unlock();
}
// The same, straight out of a file: `at` is a byte offset to little endian samples.
void eng_sound_raw(uint32_t id, const uint8_t *data, size_t n, uint64_t at, uint64_t frames, uint32_t ch, uint32_t rate) {
    if (ch < 1 || ch > 2 || at > n || frames > (n - at) / (2 * ch)) return;
    int16_t *c = SDL_malloc(frames * ch * 2); if (!c) return; SDL_memcpy(c, data + at, frames * ch * 2); eng_sound(id, c, frames * ch, ch, rate); SDL_free(c);
}
// Starts a sound and answers its voice, or 0. When every voice is busy the quietest one-shot gives way.
uint32_t eng_play(uint32_t snd, float l, float r, float speed, uint32_t loop) {
    if (snd >= SOUNDS || !A.snd[snd].p) return 0;
    lock(); int best = -1; float q = l + r;
    for (int i = 0; i < VOICES; i++) { if (!A.v[i].on) { best = i; break; } if (!A.v[i].loop && A.v[i].tl + A.v[i].tr < q) { q = A.v[i].tl + A.v[i].tr; best = i; } }
    uint32_t id = 0;
    if (best >= 0) { id = A.next++; if (!A.next) A.next = 1; A.v[best] = (Voice){ .id = id, .snd = snd, .on = true, .loop = loop, .step = speed * A.snd[snd].rate / (double)RATE, .gl = loop ? 0 : l, .gr = loop ? 0 : r, .tl = l, .tr = r, .k = loop ? 0.00012f : 0.004f }; }
    unlock(); return id;
}
void eng_voice(uint32_t id, float l, float r, float speed) {
    lock(); for (int i = 0; i < VOICES; i++) if (A.v[i].on && A.v[i].id == id) { A.v[i].tl = l; A.v[i].tr = r; A.v[i].step = speed * A.snd[A.v[i].snd].rate / (double)RATE; } unlock();
}
void eng_stop(uint32_t id) { lock(); for (int i = 0; i < VOICES; i++) if (A.v[i].on && A.v[i].id == id) { A.v[i].tl = A.v[i].tr = 0; A.v[i].stop = true; } unlock(); }
void eng_master(float gain, float cut) { lock(); A.tmaster = gain; A.tcut = cut; unlock(); }
void eng_audio_hold(uint32_t on) { if (on) lock(); else unlock(); }
// Mixes without a device, so a run can be listened to and measured offline.
void eng_mix(float *out, size_t n) { mix(out, (uint32_t)(n / 2)); }

// ---- the outside world ------------------------------------------------------------------------
uint64_t eng_clock(void) { return (uint64_t)time(NULL); }
// Sends everything the process says about its own death to a file, for builds without a console.
void eng_log(const uint8_t *path, size_t pn) {
    char p[1024]; SDL_snprintf(p, sizeof p, "%.*s", (int)pn, path);
#ifdef _WIN32
    wchar_t wide[1024]; if (!MultiByteToWideChar(CP_UTF8, 0, p, -1, wide, 1024) || !_wfreopen(wide, L"w", stderr)) return;
    if (_fileno(stdout) < 0) (void)!freopen("NUL", "w", stdout);
    _dup2(_fileno(stderr), _fileno(stdout));
    HANDLE f = (HANDLE)_get_osfhandle(_fileno(stderr)); SetStdHandle(STD_ERROR_HANDLE, f); SetStdHandle(STD_OUTPUT_HANDLE, f);
#else
    if (!freopen(p, "w", stderr)) return;
    dup2(fileno(stderr), fileno(stdout));
#endif
    setvbuf(stderr, NULL, _IONBF, 0);
}
