/* glamorput.so (LD_PRELOAD): an X server that draws in software made to treat windows as Xwayland's glamor does
 * (glamor_drawable_effective_depth): XPutImage / XShmPutImage into a 32-bit window with a 24-bit ancestor other
 * than the root make the pixels opaque. Pixmaps and copies keep the alpha, as there. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdlib.h>
#include <string.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/extensions/XShm.h>
static int quiet(Display *d, XErrorEvent *e) { return 0; }
static int opaque(Display *d, Drawable w)
{
    XErrorHandler old; XWindowAttributes a; Window root, parent, *kids = NULL; unsigned n; int ret = 0;
    XSync(d, False); old = XSetErrorHandler(quiet); memset(&a, 0, sizeof(a));
    if (XGetWindowAttributes(d, w, &a) && a.depth == 32)
        while (XQueryTree(d, w, &root, &parent, &kids, &n)) {
            if (kids) XFree(kids);
            kids = NULL;
            if (!parent || parent == root || !XGetWindowAttributes(d, parent, &a)) break;
            if (a.depth == 24) { ret = 1; break; }
            w = parent;
        }
    XSync(d, False); XSetErrorHandler(old); return ret;
}
static XImage *solid(XImage *i, int sx, int sy, unsigned w, unsigned h, char **data)
{
    unsigned x, y; XImage *o; unsigned *p = malloc(w * h * 4);
    for (y = 0; y < h; y++) for (x = 0; x < w; x++)
        p[y * w + x] = *(unsigned *)(i->data + (sy + y) * i->bytes_per_line + (sx + x) * 4) | 0xff000000;
    o = malloc(sizeof(*o)); *o = *i; o->width = w; o->height = h; o->xoffset = 0; o->bytes_per_line = w * 4; o->data = *data = (char *)p; o->obdata = NULL;
    return o;
}
int XPutImage(Display *d, Drawable w, GC gc, XImage *i, int sx, int sy, int x, int y, unsigned cx, unsigned cy)
{
    static int (*real)(Display *, Drawable, GC, XImage *, int, int, int, int, unsigned, unsigned); char *data; XImage *o; int r;
    if (!real) real = dlsym(RTLD_NEXT, "XPutImage");
    if (i->depth != 32 || !opaque(d, w)) return real(d, w, gc, i, sx, sy, x, y, cx, cy);
    o = solid(i, sx, sy, cx, cy, &data); r = real(d, w, gc, o, 0, 0, x, y, cx, cy); free(data); free(o); return r;
}
Bool XShmPutImage(Display *d, Drawable w, GC gc, XImage *i, int sx, int sy, int x, int y, unsigned cx, unsigned cy, Bool ev)
{
    static Bool (*real)(Display *, Drawable, GC, XImage *, int, int, int, int, unsigned, unsigned, Bool);
    if (!real) real = dlsym(RTLD_NEXT, "XShmPutImage");
    if (i->depth != 32 || !opaque(d, w)) return real(d, w, gc, i, sx, sy, x, y, cx, cy, ev);
    return XPutImage(d, w, gc, i, sx, sy, x, y, cx, cy) >= 0;
}
