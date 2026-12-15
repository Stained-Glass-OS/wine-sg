/* test/dinputrudder-gate.sh: DirectInput before 8 lists a HID stick with a simulation rudder as
 * DIDEVTYPEJOYSTICK_RUDDER, as Windows does (wine-sg 2875; the 12 enumeration answers from a cache made at
 * version 8, which had lost the rudder: DIDEVTYPEJOYSTICK_UNKNOWN). DirectInput 8 still says a joystick. */
#define COBJMACROS
#define DIRECTINPUT_VERSION 0x0800
#include <windows.h>
#include <initguid.h>
#include <dinput.h>
#include <stdio.h>

DEFINE_GUID(IID_IDirectInput7W_sg, 0x9a4cb685,0x236d,0x11d3,0x8e,0x9d,0x00,0xc0,0x4f,0x68,0x44,0xae);
typedef HRESULT (WINAPI *enum7_fn)(void *, DWORD, LPDIENUMDEVICESCALLBACKW, void *, DWORD);
#define VT(o) (*(void ***)(o))

static int failures;
static void check(int ok, const char *what, DWORD v)
{
    printf("%s  %s (%#lx)\n", ok ? "ok  " : "FAIL", what, v);
    if (!ok) failures++;
}

struct found { DWORD type; int have; };

static BOOL CALLBACK collect(const DIDEVICEINSTANCEW *inst, void *ctx)
{
    struct found *f = ctx;
    if (wcsstr(inst->tszProductName, L"SG Test Rudder Stick") && !f->have) { f->type = inst->dwDevType; f->have = 1; }
    return DIENUM_CONTINUE;
}

int main(void)
{
    HRESULT (WINAPI *create_ex)(HINSTANCE, DWORD, REFIID, void **, IUnknown *) =
        (void *)GetProcAddress(LoadLibraryA("dinput.dll"), "DirectInputCreateEx");
    HINSTANCE inst = GetModuleHandleW(NULL);
    IDirectInput8W *di8;
    struct found v8 = {0}, v7 = {0}, v5 = {0};
    void *di7;
    HRESULT hr;

    hr = DirectInput8Create(inst, 0x0800, &IID_IDirectInput8W, (void **)&di8, NULL);
    if (hr == S_OK)
    {
        IDirectInput8_EnumDevices(di8, DI8DEVCLASS_GAMECTRL, collect, &v8, DIEDFL_ATTACHEDONLY);
        IDirectInput8_Release(di8);
    }
    if (!v8.have) { printf("SKIP  the rudder stick is not listed (no uinput device)\n"); return 77; }
    check(GET_DIDEVICE_TYPE(v8.type) == DI8DEVTYPE_JOYSTICK, "version 0x800: a joystick", v8.type);

    if (!create_ex) { check(0, "dinput exports DirectInputCreateEx", 0); return 1; }
    /* first after version 8 (the cache made at 8), then 5 */
    hr = create_ex(inst, 0x0700, &IID_IDirectInput7W_sg, &di7, NULL);
    check(hr == S_OK, "DirectInputCreateEx(0x700)", hr);
    if (hr == S_OK)
    {
        ((enum7_fn)VT(di7)[4])(di7, DIDEVTYPE_JOYSTICK, collect, &v7, DIEDFL_ATTACHEDONLY);
        IUnknown_Release((IUnknown *)di7);
    }
    check(v7.have && GET_DIDEVICE_TYPE(v7.type) == DIDEVTYPE_JOYSTICK &&
          GET_DIDEVICE_SUBTYPE(v7.type) == DIDEVTYPEJOYSTICK_RUDDER, "version 0x700: DIDEVTYPEJOYSTICK_RUDDER", v7.type);
    hr = create_ex(inst, 0x0500, &IID_IDirectInput7W_sg, &di7, NULL);
    if (hr == S_OK)
    {
        ((enum7_fn)VT(di7)[4])(di7, DIDEVTYPE_JOYSTICK, collect, &v5, DIEDFL_ATTACHEDONLY);
        IUnknown_Release((IUnknown *)di7);
        check(v5.have && GET_DIDEVICE_SUBTYPE(v5.type) == DIDEVTYPEJOYSTICK_RUDDER,
              "version 0x500: DIDEVTYPEJOYSTICK_RUDDER", v5.type);
    }
    printf("RESULT: %s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
