/* SPDX-License-Identifier: MIT
 * Redirect the vendor camera library's Debian-specific EGL lookup.
 * The symbol-local approach follows jetpack-nixos' dlopen-override package.
 */
#include <dlfcn.h>
#include <string.h>

void *nano_argus_dlopen(const char *filename, int flags)
{
    if (filename && !strcmp(filename,
            "/usr/lib/aarch64-linux-gnu/tegra-egl/libEGL_nvidia.so.0"))
        filename = NANO_ARGUS_EGL;
    return dlopen(filename, flags);
}
