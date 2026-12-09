/* SPDX-License-Identifier: MIT
 * Non-capturing desktop graphics correctness: render our own X11 window
 * via a direct NVIDIA GLX context and validate its back buffer and X image.
 */
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <GL/gl.h>
#include <GL/glx.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>


static const unsigned char colors[4][3] = {
    {255,0,0}, {0,255,0}, {0,0,255}, {255,255,255}
};
static int rgb_error(unsigned char r, unsigned char g, unsigned char b, int q)
{
    return abs((int)r-colors[q][0]) > 1 ||
           abs((int)g-colors[q][1]) > 1 ||
           abs((int)b-colors[q][2]) > 1;
}
static unsigned char decode(unsigned long pixel, unsigned long mask)
{
    if (!mask) return 0;
    unsigned shift=0;
    while (((mask >> shift)&1UL)==0) ++shift;
    unsigned long max=mask >> shift;
    return (unsigned char)(((pixel & mask) >> shift)*255UL/max);
}
static int provenance(void)
{
    FILE *f=fopen("/proc/self/maps","r");
    if (!f) return 0;
    char line[4096]; int vendor=0, bad=0;
    const char *root=getenv("NANO_GRAPHICS_ROOT");
    if (!root) { fclose(f); return 0; }
    while (fgets(line,sizeof(line),f)) {
        char *path=strchr(line,'/');
        if (!path || !strstr(path,"libGLX_nvidia.so")) continue;
        printf("GLX_MAPPED=%s",path);
        if (strncmp(path,root,strlen(root))==0 && path[strlen(root)]=='/') vendor=1;
        else bad=1;
    }
    fclose(f); return vendor && !bad;
}
int main(void)
{
    Display *d=XOpenDisplay(NULL);
    if (!d) { fprintf(stderr,"XOpenDisplay failed\n"); return 1; }
    int attrs[]={GLX_RGBA, GLX_DOUBLEBUFFER, GLX_RED_SIZE,8,GLX_GREEN_SIZE,8,GLX_BLUE_SIZE,8,None};
    int screen=DefaultScreen(d), major=0,minor=0,rc=1;
    XVisualInfo *v=glXChooseVisual(d,screen,attrs);
    if (!v || !glXQueryVersion(d,&major,&minor)) { fprintf(stderr,"GLX visual/version unavailable\n"); return 1; }
    const char *server=glXQueryServerString(d,screen,GLX_VENDOR);
    printf("GLX_VERSION=%d.%d SERVER_VENDOR=%s SCREEN=%dx%d\n",major,minor,server?server:"?",DisplayWidth(d,screen),DisplayHeight(d,screen));
    int W=128,H=128;
    const char *full=getenv("NANO_DISPLAY_FULLSCREEN");
    if (full && !strcmp(full,"1")) {
        W=DisplayWidth(d,screen); H=DisplayHeight(d,screen);
        if (W<2 || H<2 || W>4096 || H>4096) {
            fprintf(stderr,"Unexpected physical screen dimensions\n");
            return 1;
        }
    }
    unsigned char *pixels=NULL;
    XSetWindowAttributes wa={0};
    wa.colormap=XCreateColormap(d,RootWindow(d,screen),v->visual,AllocNone);
    wa.event_mask=StructureNotifyMask;
    Window w=XCreateWindow(d,RootWindow(d,screen),0,0,W,H,0,v->depth,InputOutput,v->visual,CWColormap|CWEventMask,&wa);
    XStoreName(d,w,"Jetson Nano synthetic GLX test");
    XMapWindow(d,w);
    XEvent ev;
    do { XNextEvent(d,&ev); } while (ev.type!=MapNotify || ev.xmap.window!=w);
    GLXContext ctx=glXCreateContext(d,v,NULL,True);
    if (!ctx || !glXMakeCurrent(d,w,ctx)) { fprintf(stderr,"GLX context failed\n"); goto cleanup; }
    const char *vendor=(const char*)glGetString(GL_VENDOR);
    const char *renderer=(const char*)glGetString(GL_RENDERER);
    const char *version=(const char*)glGetString(GL_VERSION);
    int direct=glXIsDirect(d,ctx);
    printf("GL_VENDOR=%s\nGL_RENDERER=%s\nGL_VERSION=%s\nGLX_DIRECT=%d\n",vendor?vendor:"?",renderer?renderer:"?",version?version:"?",direct);
    if (!direct || !vendor || !strstr(vendor,"NVIDIA") || !renderer || !strstr(renderer,"Tegra") || !server || !strstr(server,"NVIDIA")) goto cleanup;
    glViewport(0,0,W,H);
    glDisable(GL_DITHER);
    glEnable(GL_SCISSOR_TEST);
    for (int q=0;q<4;q++) {
        glScissor((q&1)*(W/2),(q>>1)*(H/2),(q&1)?W-W/2:W/2,(q>>1)?H-H/2:H/2);
        glClearColor(colors[q][0]/255.f,colors[q][1]/255.f,colors[q][2]/255.f,1);
        glClear(GL_COLOR_BUFFER_BIT);
    }
    glDisable(GL_SCISSOR_TEST);
    glFinish();
    pixels=malloc((size_t)W*H*3);
    if (!pixels) goto cleanup;
    glPixelStorei(GL_PACK_ALIGNMENT,1);
    glReadBuffer(GL_BACK);
    glReadPixels(0,0,W,H,GL_RGB,GL_UNSIGNED_BYTE,pixels);
    int mismatches=0;
    for (int y=0;y<H;y++) for (int x=0;x<W;x++) {
        unsigned char *p=pixels+3*(y*W+x);
        mismatches+=rgb_error(p[0],p[1],p[2],(x>=W/2)+2*(y>=H/2));
    }
    printf("GLX_BACK_BUFFER_MISMATCHES=%d\n",mismatches);
    if (mismatches || glGetError()!=GL_NO_ERROR || !provenance()) goto cleanup;
    glXSwapBuffers(d,w);
    glXWaitGL();
    XSync(d,False);
    puts("GLX_SWAP=PASS");
    XImage *im=XGetImage(d,w,0,0,W,H,AllPlanes,ZPixmap);
    if (!im) { fprintf(stderr,"XGetImage failed after swap\n"); goto cleanup; }
    mismatches=0;
    for (int y=0;y<H;y++) for (int x=0;x<W;x++) {
        unsigned long p=XGetPixel(im,x,y);
        mismatches+=rgb_error(decode(p,im->red_mask),decode(p,im->green_mask),decode(p,im->blue_mask),(x>=W/2)+2*((H-1-y)>=H/2));
    }
    XDestroyImage(im);
    printf("GLX_X_WINDOW_MISMATCHES=%d\n",mismatches);
    if (!mismatches) {
        printf("GLX_WINDOW_CHECK=PASS pixels=%d\n", W*H); rc=0;
        const char *hold=getenv("NANO_DISPLAY_HOLD_SEC");
        long sec=hold ? strtol(hold,NULL,10) : 0;
        if (sec>0 && sec<=30) {
            printf("GLX_VISUAL_PATTERN_HOLD=%lds\n",sec);
            fflush(stdout); sleep((unsigned)sec);
        }
    }
cleanup:
    free(pixels);
    if (ctx) { glXMakeCurrent(d,None,NULL); glXDestroyContext(d,ctx); }
    XDestroyWindow(d,w);
    XFreeColormap(d,wa.colormap);
    XFree(v);
    XCloseDisplay(d);
    return rc;
}
