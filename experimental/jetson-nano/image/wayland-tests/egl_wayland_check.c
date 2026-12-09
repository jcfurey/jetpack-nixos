// SPDX-License-Identifier: MIT
// Synthetic EGL/Wayland window: verify real NVIDIA rendering and a frame callback.
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES2/gl2.h>
#include <wayland-client.h>
#include <wayland-egl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "xdg-shell-client-protocol.h"

static struct wl_compositor *compositor;
static struct xdg_wm_base *wm;
static int configured, rendered, closed;

static void ping(void *data, struct xdg_wm_base *base, uint32_t serial) {
    (void)data;
    xdg_wm_base_pong(base, serial);
}
static const struct xdg_wm_base_listener wm_listener = { .ping = ping };
static void registry_global(void *data, struct wl_registry *registry, uint32_t name,
                            const char *interface, uint32_t version) {
    (void)data;
    if (strcmp(interface, wl_compositor_interface.name) == 0)
        compositor = wl_registry_bind(registry, name, &wl_compositor_interface, version < 4 ? version : 4);
    else if (strcmp(interface, xdg_wm_base_interface.name) == 0) {
        wm = wl_registry_bind(registry, name, &xdg_wm_base_interface, 1);
        xdg_wm_base_add_listener(wm, &wm_listener, NULL);
    }
}
static void registry_remove(void *data, struct wl_registry *registry, uint32_t name) {
    (void)data; (void)registry; (void)name;
}
static const struct wl_registry_listener registry_listener = {
    .global = registry_global, .global_remove = registry_remove
};
static void surface_configure(void *data, struct xdg_surface *surface, uint32_t serial) {
    (void)data;
    xdg_surface_ack_configure(surface, serial);
    configured = 1;
}
static const struct xdg_surface_listener surface_listener = { .configure = surface_configure };
static void toplevel_configure(void *data, struct xdg_toplevel *toplevel, int32_t w, int32_t h,
                               struct wl_array *states) {
    (void)data; (void)toplevel; (void)w; (void)h; (void)states;
}
static void toplevel_close(void *data, struct xdg_toplevel *toplevel) {
    (void)data; (void)toplevel; closed = 1;
}
static const struct xdg_toplevel_listener toplevel_listener = {
    .configure = toplevel_configure, .close = toplevel_close
};
static void frame_done(void *data, struct wl_callback *callback, uint32_t time) {
    (void)data; (void)time;
    rendered = 1;
    wl_callback_destroy(callback);
}
static const struct wl_callback_listener frame_listener = { .done = frame_done };

static void fail(const char *message) {
    fprintf(stderr, "%s (EGL error 0x%x)\n", message, eglGetError());
    exit(1);
}
int main(void) {
    struct wl_display *display = wl_display_connect(NULL);
    if (!display) fail("Wayland connection failed");
    struct wl_registry *registry = wl_display_get_registry(display);
    wl_registry_add_listener(registry, &registry_listener, NULL);
    if (wl_display_roundtrip(display) < 0 || !compositor || !wm)
        fail("Compositor or xdg-shell missing");
    struct wl_surface *surface = wl_compositor_create_surface(compositor);
    struct xdg_surface *xdg = xdg_wm_base_get_xdg_surface(wm, surface);
    xdg_surface_add_listener(xdg, &surface_listener, NULL);
    struct xdg_toplevel *top = xdg_surface_get_toplevel(xdg);
    xdg_toplevel_add_listener(top, &toplevel_listener, NULL);
    xdg_toplevel_set_title(top, "Nano Wayland EGL validation");
    wl_surface_commit(surface);
    while (!configured && !closed)
        if (wl_display_dispatch(display) < 0) fail("Configure failed");
    if (closed) fail("Window closed before configure");
    struct wl_egl_window *window = wl_egl_window_create(surface, 320, 240);
    if (!window) fail("wl_egl_window_create failed");
    EGLDisplay egl = eglGetPlatformDisplay(EGL_PLATFORM_WAYLAND_KHR, display, NULL);
    EGLint major, minor;
    if (egl == EGL_NO_DISPLAY || !eglInitialize(egl, &major, &minor)) fail("EGL initialization failed");
    const char *vendor = eglQueryString(egl, EGL_VENDOR);
    printf("EGL_VENDOR=%s EGL=%d.%d\n", vendor ? vendor : "(null)", major, minor);
    if (!vendor || !strstr(vendor, "NVIDIA")) fail("Not the NVIDIA EGL vendor");
    const EGLint attrs[] = {
        EGL_SURFACE_TYPE, EGL_WINDOW_BIT, EGL_RENDERABLE_TYPE, EGL_OPENGL_ES2_BIT,
        EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8, EGL_NONE
    };
    EGLConfig config;
    EGLint count;
    if (!eglChooseConfig(egl, attrs, &config, 1, &count) || count < 1) fail("No compatible window config");
    if (!eglBindAPI(EGL_OPENGL_ES_API)) fail("eglBindAPI failed");
    const EGLint context_attrs[] = { EGL_CONTEXT_CLIENT_VERSION, 2, EGL_NONE };
    EGLContext context = eglCreateContext(egl, config, EGL_NO_CONTEXT, context_attrs);
    EGLSurface es = eglCreateWindowSurface(egl, config, (EGLNativeWindowType)window, NULL);
    if (context == EGL_NO_CONTEXT || es == EGL_NO_SURFACE || !eglMakeCurrent(egl, es, es, context))
        fail("EGL window context failed");
    const char *renderer = (const char *)glGetString(GL_RENDERER);
    printf("GL_RENDERER=%s\n", renderer ? renderer : "(null)");
    if (!renderer || (!strstr(renderer, "NVIDIA") && !strstr(renderer, "Tegra")))
        fail("Not the Tegra GPU renderer");
    glViewport(0, 0, 320, 240);
    glClearColor(0.25f, 0.50f, 0.75f, 1.0f);
    glClear(GL_COLOR_BUFFER_BIT);
    unsigned char pixel[4] = {0};
    glReadPixels(160, 120, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, pixel);
    if (glGetError() != GL_NO_ERROR || abs(pixel[0]-64)>2 || abs(pixel[1]-128)>2 || abs(pixel[2]-191)>2)
        fail("Unexpected GPU pixel readback");
    puts("WAYLAND_EGL_READBACK=PASS");
    struct wl_callback *callback = wl_surface_frame(surface);
    wl_callback_add_listener(callback, &frame_listener, NULL);
    if (!eglSwapBuffers(egl, es)) fail("EGL swap failed");
    while (!rendered && !closed)
        if (wl_display_dispatch(display) < 0) fail("Frame callback failed");
    if (!rendered) fail("No frame callback");
    puts("WAYLAND_FRAME_CALLBACK=PASS");
    eglMakeCurrent(egl, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    eglDestroySurface(egl, es);
    eglDestroyContext(egl, context);
    eglTerminate(egl);
    wl_egl_window_destroy(window);
    xdg_toplevel_destroy(top);
    xdg_surface_destroy(xdg);
    wl_surface_destroy(surface);
    xdg_wm_base_destroy(wm);
    wl_compositor_destroy(compositor);
    wl_registry_destroy(registry);
    wl_display_disconnect(display);
    return 0;
}
