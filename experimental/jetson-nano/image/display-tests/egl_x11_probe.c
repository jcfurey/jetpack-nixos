/* SPDX-License-Identifier: MIT
 * Verify native X11 EGL window surfaces using our own synthetic pattern.
 */
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <EGL/egl.h>
#include <GLES2/gl2.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { W = 128, H = 128 };
static const unsigned char colors[4][3] = {
    {255,0,0}, {0,255,0}, {0,0,255}, {255,255,255}
};
static int rgb_error(unsigned char r,unsigned char g,unsigned char b,int q)
{
    return abs((int)r-colors[q][0])>1 || abs((int)g-colors[q][1])>1 ||
           abs((int)b-colors[q][2])>1;
}
static unsigned char decode(unsigned long p,unsigned long mask)
{
    if (!mask) return 0;
    unsigned shift=0;
    while (((mask>>shift)&1UL)==0) ++shift;
    return (unsigned char)(((p&mask)>>shift)*255UL/(mask>>shift));
}
static int provenance(void)
{
    const char *root=getenv("NANO_GRAPHICS_ROOT");
    FILE *f=fopen("/proc/self/maps","r");
    if (!f || !root) { if (f) fclose(f); return 0; }
    char line[4096]; int mapped=0,bad=0;
    while(fgets(line,sizeof(line),f)) {
        const char *p=strchr(line,'/');
        if (!p || !strstr(p,"libEGL_nvidia.so")) continue;
        if (strncmp(p,root,strlen(root))==0 && p[strlen(root)]=='/') {
            if (!mapped) printf("EGL_X11_MAPPED=%s",p);
            mapped=1;
        } else bad=1;
    }
    fclose(f);
    return mapped && !bad;
}
int main(void)
{
    Display *d=XOpenDisplay(NULL);
    if (!d) return 1;
    EGLDisplay e=eglGetDisplay((EGLNativeDisplayType)d);
    EGLint major=0,minor=0;
    if (e==EGL_NO_DISPLAY || !eglInitialize(e,&major,&minor)) {
        fprintf(stderr,"EGL X11 initialize failed: 0x%x\n",eglGetError()); return 1;
    }
    const char *vendor=eglQueryString(e,EGL_VENDOR);
    printf("EGL_X11_VERSION=%d.%d VENDOR=%s\n",major,minor,vendor?vendor:"?");
    if (!vendor || !strstr(vendor,"NVIDIA") || !eglBindAPI(EGL_OPENGL_ES_API)) return 1;
    EGLint a[]={EGL_SURFACE_TYPE,EGL_WINDOW_BIT,EGL_RENDERABLE_TYPE,EGL_OPENGL_ES2_BIT,
        EGL_RED_SIZE,8,EGL_GREEN_SIZE,8,EGL_BLUE_SIZE,8,EGL_NONE};
    EGLConfig cfg; EGLint n=0,vis=0;
    if (!eglChooseConfig(e,a,&cfg,1,&n)||n==0||!eglGetConfigAttrib(e,cfg,EGL_NATIVE_VISUAL_ID,&vis)) return 1;
    XVisualInfo want={0}; want.visualid=(VisualID)vis; int count=0;
    XVisualInfo *v=XGetVisualInfo(d,VisualIDMask,&want,&count);
    if (!v || count==0) return 1;
    XSetWindowAttributes wa={0};
    wa.colormap=XCreateColormap(d,RootWindow(d,v->screen),v->visual,AllocNone);
    wa.event_mask=StructureNotifyMask;
    Window w=XCreateWindow(d,RootWindow(d,v->screen),0,0,W,H,0,v->depth,InputOutput,v->visual,CWColormap|CWEventMask,&wa);
    XStoreName(d,w,"Jetson Nano EGL X11 synthetic test");
    XMapWindow(d,w);
    XEvent event; do { XNextEvent(d,&event); } while(event.type!=MapNotify || event.xmap.window!=w);
    EGLint ca[]={EGL_CONTEXT_CLIENT_VERSION,2,EGL_NONE};
    EGLContext ctx=eglCreateContext(e,cfg,EGL_NO_CONTEXT,ca);
    EGLSurface surface=eglCreateWindowSurface(e,cfg,(EGLNativeWindowType)w,NULL);
    int rc=1;
    if (ctx==EGL_NO_CONTEXT || surface==EGL_NO_SURFACE || !eglMakeCurrent(e,surface,surface,ctx)) {
        fprintf(stderr,"EGL window/context failed: 0x%x\n",eglGetError()); goto cleanup;
    }
    const char *renderer=(const char*)glGetString(GL_RENDERER);
    printf("EGL_X11_RENDERER=%s GLES=%s\n",renderer?renderer:"?",glGetString(GL_VERSION));
    if(!renderer || !strstr(renderer,"Tegra") || !provenance()) goto cleanup;
    glViewport(0,0,W,H); glDisable(GL_DITHER); glEnable(GL_SCISSOR_TEST);
    for(int q=0;q<4;q++) {
        glScissor((q&1)*(W/2),(q>>1)*(H/2),W/2,H/2);
        glClearColor(colors[q][0]/255.f,colors[q][1]/255.f,colors[q][2]/255.f,1);
        glClear(GL_COLOR_BUFFER_BIT);
    }
    glDisable(GL_SCISSOR_TEST); glFinish();
    unsigned char pixels[W*H*4];
    glReadPixels(0,0,W,H,GL_RGBA,GL_UNSIGNED_BYTE,pixels);
    int mismatches=0;
    for(int y=0;y<H;y++) for(int x=0;x<W;x++) {
        unsigned char *p=pixels+4*(y*W+x);
        mismatches+=rgb_error(p[0],p[1],p[2],(x>=W/2)+2*(y>=H/2));
    }
    printf("EGL_X11_BACK_BUFFER_MISMATCHES=%d\n",mismatches);
    if(mismatches || glGetError()!=GL_NO_ERROR || !eglSwapBuffers(e,surface)) goto cleanup;
    eglWaitClient(); XSync(d,False);
    puts("EGL_X11_SWAP=PASS");
    XImage *im=XGetImage(d,w,0,0,W,H,AllPlanes,ZPixmap);
    if(!im) goto cleanup;
    mismatches=0;
    for(int y=0;y<H;y++) for(int x=0;x<W;x++) {
        unsigned long p=XGetPixel(im,x,y);
        mismatches+=rgb_error(decode(p,im->red_mask),decode(p,im->green_mask),decode(p,im->blue_mask),(x>=W/2)+2*(y<H/2));
    }
    XDestroyImage(im);
    printf("EGL_X11_WINDOW_MISMATCHES=%d\n",mismatches);
    if(!mismatches) { puts("EGL_X11_WINDOW_CHECK=PASS"); rc=0; }
cleanup:
    eglMakeCurrent(e,EGL_NO_SURFACE,EGL_NO_SURFACE,EGL_NO_CONTEXT);
    if(surface!=EGL_NO_SURFACE) eglDestroySurface(e,surface);
    if(ctx!=EGL_NO_CONTEXT) eglDestroyContext(e,ctx);
    eglTerminate(e); XDestroyWindow(d,w); XFreeColormap(d,wa.colormap);
    XFree(v); XCloseDisplay(d); return rc;
}
