/* test/vksurflist-gate.sh (patches/sg/8330; ledger i1425): two Vulkan surfaces for one window, the
 * first destroyed after the second made it invalid, then the window destroyed. Prints "ok" when the
 * calls succeeded; the gate reads the driver's trace (+vulkan) for what was detached. */
#include <windows.h>
#include <stdio.h>

typedef int VkResult;
typedef unsigned long long VkSurfaceKHR;
typedef struct { int sType; const void *pNext; const char *name; unsigned ver; const char *engine; unsigned ever; unsigned api; } VkAppInfo;
typedef struct { int sType; const void *pNext; unsigned flags; const VkAppInfo *app; unsigned nlayers; const char *const *layers; unsigned next; const char *const *exts; } VkInstInfo;
typedef struct { int sType; const void *pNext; unsigned flags; HINSTANCE hinstance; HWND hwnd; } VkWin32SurfaceInfo;
typedef VkResult (WINAPI *PFN_create)(const VkInstInfo *, const void *, void **);
typedef void (WINAPI *PFN_destroy)(void *, const void *);
typedef void *(WINAPI *PFN_gipa)(void *, const char *);
typedef VkResult (WINAPI *PFN_surf)(void *, const VkWin32SurfaceInfo *, const void *, VkSurfaceKHR *);
typedef void (WINAPI *PFN_dsurf)(void *, VkSurfaceKHR, const void *);

int main(void)
{
    static const char *exts[] = { "VK_KHR_surface", "VK_KHR_win32_surface" };
    VkAppInfo app = { 0, NULL, "vksurflist", 1, "none", 1, (1u << 22) | (1u << 12) };
    VkInstInfo info = { 1, NULL, 0, &app, 0, NULL, 2, exts };
    VkWin32SurfaceInfo si = { 1000009000, NULL, 0, GetModuleHandleW(NULL), NULL };
    HMODULE vk = LoadLibraryA("vulkan-1.dll");
    PFN_create create; PFN_destroy destroy; PFN_gipa gipa; PFN_surf surf; PFN_dsurf dsurf;
    void *instance = NULL;
    VkSurfaceKHR a = 0, b = 0;
    HWND hwnd;

    if (!vk) { printf("no vulkan-1\n"); return 0; }
    create = (PFN_create)GetProcAddress(vk, "vkCreateInstance");
    destroy = (PFN_destroy)GetProcAddress(vk, "vkDestroyInstance");
    gipa = (PFN_gipa)GetProcAddress(vk, "vkGetInstanceProcAddr");
    if (!create || create(&info, NULL, &instance)) { printf("no instance\n"); return 0; }
    surf = (PFN_surf)gipa(instance, "vkCreateWin32SurfaceKHR");
    dsurf = (PFN_dsurf)gipa(instance, "vkDestroySurfaceKHR");
    hwnd = CreateWindowW(L"static", L"vksurflist", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 0, 0, 200, 150, 0, 0, 0, 0);
    si.hwnd = hwnd;
    if (surf(instance, &si, NULL, &a) || surf(instance, &si, NULL, &b)) { printf("no surface\n"); return 0; }
    printf("window %p\n", hwnd);
    fflush(stdout);
    dsurf(instance, a, NULL);           /* the first: invalid since the second was made */
    DestroyWindow(hwnd);                /* walks the window's surfaces */
    dsurf(instance, b, NULL);
    destroy(instance, NULL);
    printf("ok\n");
    fflush(stdout);
    return 0;
}
