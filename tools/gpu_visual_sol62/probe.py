#!/usr/bin/env python3
"""Isolated OpenGL ES visual probe. Requires Mesa EGL + NumPy, no game saves."""
import ctypes as C
import json
import math
import time

import numpy as np


def fn(lib, name, ret, *args):
    f = getattr(lib, name)
    f.restype, f.argtypes = ret, args
    return f


P, I, U, F, S = C.c_void_p, C.c_int, C.c_uint, C.c_float, C.c_char_p
egl = C.CDLL("libEGL.so.1")
gl = C.CDLL("libGLESv2.so.2")
e_platform = fn(egl, "eglGetPlatformDisplay", P, U, P, P)
display = e_platform(0x31DD, None, None)  # EGL_PLATFORM_SURFACELESS_MESA
major, minor = I(), I()
assert fn(egl, "eglInitialize", U, P, P, P)(display, C.byref(major), C.byref(minor))
assert fn(egl, "eglBindAPI", U, U)(0x30A0)  # OpenGL ES
attrs = (I * 15)(0x3033, 1, 0x3040, 0x40, 0x3024, 8, 0x3023, 8, 0x3022, 8, 0x3021, 8, 0x3025, 0, 0x3038)
config, num = P(), I()
assert fn(egl, "eglChooseConfig", U, P, P, P, I, P)(display, attrs, C.byref(config), 1, C.byref(num))
assert num.value == 1
W, H = 768, 416
surface = fn(egl, "eglCreatePbufferSurface", P, P, P, P)(
    display, config, (I * 5)(0x3057, W, 0x3056, H, 0x3038)
)
context = fn(egl, "eglCreateContext", P, P, P, P, P)(
    display, config, None, (I * 3)(0x3098, 3, 0x3038)
)
assert surface and context
assert fn(egl, "eglMakeCurrent", U, P, P, P, P)(display, surface, surface, context)
string = fn(gl, "glGetString", S, U)
print(json.dumps({"renderer": string(0x1F01).decode(), "api": string(0x1F02).decode()}))

VERT = b"""#version 300 es
precision highp float;
layout(location=0) in vec4 row0;
layout(location=1) in vec4 row1;
layout(location=2) in vec4 tint;
uniform bool shader_motion;
uniform float alpha;
uniform vec2 camera;
uniform vec2 half_size;
uniform highp sampler2D endpoints;
out vec2 uv;
flat out vec4 color;
void main() {
    vec2 q[6]=vec2[6](vec2(-3.,-5.),vec2(3.,-5.),vec2(3.,5.),
                       vec2(-3.,-5.),vec2(3.,5.),vec2(-3.,5.));
    vec2 vertex=q[gl_VertexID];
    vec2 prev_position=vec2(row0.w,row1.w);
    vec2 base=prev_position;
    if (shader_motion) {
        vec4 motion = texelFetch(endpoints, ivec2(gl_InstanceID % 256, gl_InstanceID / 256), 0);
        base = motion.xy + motion.zw * alpha;
    }
    vec2 p=base+vertex*vec2(row0.x,row1.y)-camera;
    gl_Position=vec4(p/half_size,0.,1.);
    uv=vertex/vec2(3.,5.);
    color=tint;
}
"""
FRAG = b"""#version 300 es
precision highp float;
in vec2 uv;
flat in vec4 color;
out vec4 out_color;
void main() {
    float coverage = 1.0 - smoothstep(0.67,1.02,dot(uv,uv));
    out_color = vec4(color.rgb*(0.94+uv.x*0.06),color.a*coverage);
}
"""
make_shader = fn(gl, "glCreateShader", U, U)
shader_source = fn(gl, "glShaderSource", None, U, I, P, P)
compile_shader = fn(gl, "glCompileShader", None, U)
shader_iv = fn(gl, "glGetShaderiv", None, U, U, P)
shader_log = fn(gl, "glGetShaderInfoLog", None, U, I, P, P)
program = fn(gl, "glCreateProgram", U)()
for code, kind in ((VERT, 0x8B31), (FRAG, 0x8B30)):
    shader = make_shader(kind)
    src = S(code)
    shader_source(shader, 1, C.byref(src), None)
    compile_shader(shader)
    ok = I()
    shader_iv(shader, 0x8B81, C.byref(ok))
    if not ok.value:
        log = C.create_string_buffer(4096)
        shader_log(shader, 4096, None, log)
        raise AssertionError(log.value)
    fn(gl, "glAttachShader", None, U, U)(program, shader)
fn(gl, "glLinkProgram", None, U)(program)
ok = I()
fn(gl, "glGetProgramiv", None, U, U, P)(program, 0x8B82, C.byref(ok))
assert ok.value
fn(gl, "glUseProgram", None, U)(program)
loc = fn(gl, "glGetUniformLocation", I, U, S)
shader_motion, alpha_loc, camera_loc, size_loc = [loc(program, x) for x in
    (b"shader_motion", b"alpha", b"camera", b"half_size")]
u_i = fn(gl, "glUniform1i", None, I, I)
u_i(loc(program, b"endpoints"), 0)
u_f = fn(gl, "glUniform1f", None, I, F)
u_vec = fn(gl, "glUniform2f", None, I, F, F)
fn(gl, "glViewport", None, I, I, I, I)(0, 0, W, H)
fn(gl, "glEnable", None, U)(0x0BE2)
fn(gl, "glBlendFunc", None, U, U)(0x0302, 0x0303)
fn(gl, "glClearColor", None, F, F, F, F)(0.19, 0.24, 0.14, 1)
clear = fn(gl, "glClear", None, U)
buffer_data = fn(gl, "glBufferData", None, U, C.c_ssize_t, P, U)
buffer_sub = fn(gl, "glBufferSubData", None, U, C.c_ssize_t, C.c_ssize_t, P)
draw = fn(gl, "glDrawArraysInstanced", None, U, I, I, I)
read = fn(gl, "glReadPixels", None, I, I, I, I, U, U, P)
buf, vao = U(), U()
fn(gl, "glGenBuffers", None, I, P)(1, C.byref(buf))
fn(gl, "glGenVertexArrays", None, I, P)(1, C.byref(vao))
fn(gl, "glBindVertexArray", None, U)(vao)
fn(gl, "glBindBuffer", None, U, U)(0x8892, buf)
for k in range(3):
    fn(gl, "glEnableVertexAttribArray", None, U)(k)
    fn(gl, "glVertexAttribPointer", None, U, I, U, C.c_ubyte, I, P)(
        k, 4, 0x1406, 0, 48, P(k*16)
    )
    fn(gl, "glVertexAttribDivisor", None, U, U)(k, 1)


texture = U()
fn(gl, "glGenTextures", None, I, P)(1, C.byref(texture))
fn(gl, "glBindTexture", None, U, U)(0x0DE1, texture)
parameter = fn(gl, "glTexParameteri", None, U, U, I)
parameter(0x0DE1, 0x2801, 0x2600)
parameter(0x0DE1, 0x2800, 0x2600)
tex_image = fn(gl, "glTexImage2D", None, U, I, I, I, I, I, U, U, P)


def upload_endpoints(rows, texels):
    texels[:len(rows), :] = rows[:, [3, 7, 2, 6]]
    tex_image(0x0DE1, 0, 0x8814, 256, len(texels)//256, 0, 0x1908, 0x1406, texels.ctypes.data)


def fixture(n, seed):
    rng = np.random.default_rng(seed)
    row = np.zeros((n, 12), "f")
    row[:, [3, 7]] = rng.integers(-1600, 1601, (n, 2))/4
    row[:, [2, 6]] = rng.integers(-64, 65, (n, 2))/4
    row[:, 4+1] = rng.integers(3, 6, n)/4
    row[:, 0] = row[:, 5] * rng.choice([-1, 1], n)
    row[:, 8:12] = rng.integers(50, 230, (n, 4))/255
    return row


def cpu_pack(row, work, alpha, blend):
    np.multiply(row[:, 2], alpha, out=blend)
    np.add(row[:, 3], blend, out=work[:, 3])
    np.multiply(row[:, 6], alpha, out=blend)
    np.add(row[:, 7], blend, out=work[:, 7])


def render(n, alpha, camera, zoom, gpu):
    clear(0x4000)
    u_f(alpha_loc, alpha)
    u_vec(camera_loc, *camera)
    u_vec(size_loc, W/2/zoom, H/2/zoom)
    u_i(shader_motion, gpu)
    draw(4, 0, 6, n)
    pixels = np.empty((H, W, 4), np.uint8)
    read(0, 0, W, H, 0x1908, 0x1401, pixels.ctypes.data)
    return pixels


for n in (300, 1200, 3600):
    changed_pixels = max_channel_delta = frames = 0
    # Each snapshot is published once for B; alpha/camera move without re-upload.
    for seed in (17, 19, 29):
        rows = fixture(n, seed)
        work = rows.copy()
        blend = np.empty(n, "f")
        cases = [(a, (i*13-29,i*4-16), 0.67 + i*0.06)
                 for i, a in enumerate((0, 0.0625, 1/7, 1/3, 0.5, 0.625, 0.875, 1))]
        texels = np.zeros((math.ceil(n/256)*256, 4), "f")
        buffer_data(0x8892, rows.nbytes, rows.ctypes.data, 0x88E8)
        upload_endpoints(rows, texels)
        frozen = render(n, 0, (0, 0), 1, 1)
        moved = render(n, 1, (0, 0), 1, 1)
        assert np.any(frozen != moved), "Fixture did not exercise movement"
        assert np.any(frozen != frozen[0, 0]), "Fixture drew no pixels"
        gpu = [render(n, a, xy, z, 1) for a, xy, z in cases]
        for old, (a, xy, z) in zip(gpu, cases, strict=True):
            cpu_pack(rows, work, a, blend)
            buffer_sub(0x8892, 0, work.nbytes, work.ctypes.data)
            new = render(n, a, xy, z, 0)
            changed_pixels += int(np.any(new != old, axis=2).sum())
            max_channel_delta = max(max_channel_delta, int(np.abs(new.astype(np.int16)-old).max()))
            frames += 1

    # CPU-only portable pack proxy, explicitly excludes GL/Godot/crossings/overlay.
    def measure(on_snapshot):
        block = 320
        s = time.perf_counter_ns()
        for frame in range(block):
            a = (frame % 10) * .1  # 20 snapshot ticks vs ~200 frames per second
            if on_snapshot:
                if frame % 10 == 0:
                    np.copyto(work, rows)
                    texels[:n, :] = rows[:, [3, 7, 2, 6]]
            else:
                cpu_pack(rows, work, a, blend)
        return (time.perf_counter_ns() - s) / 1000 / block

    raw = {0: [], 1: []}
    for b in (0, 1, 1, 0, 0, 1, 1, 0):
        raw[b].append(measure(b))
    print(json.dumps({"instances": n, "comparison_frames": frames, "changed_pixels": changed_pixels,
        "max_channel_delta": max_channel_delta, "cpu_only_pack_us_per_frame_median":
        {"cpu_translation": float(np.median(raw[0])), "snapshot_pack": float(np.median(raw[1]))},
        "upload_bytes_each_full_buffer": n * 48,
        "additional_bytes_per_snapshot_texture": texels.nbytes,
        "ideal_repeat_frames_per_varying_snapshot": 10}))
    assert changed_pixels == 0, "Exact raster comparison regressed"
assert fn(gl, "glGetError", U)() == 0

