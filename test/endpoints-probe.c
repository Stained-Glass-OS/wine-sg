/* endpoints-probe: programs see the sound server's real devices (patches/sg/9714).
 *
 * On Windows the endpoints IMMDeviceEnumerator lists are the machine's devices by
 * their own names (PKEY_Device_FriendlyName) and the default endpoint is the device
 * the person chose, with that device's own ID; when the person picks another,
 * programs are told (OnDefaultDeviceChanged) the new device's ID, the default
 * endpoint is that device, and streams of the default device move with it. A device
 * plugged in is added (OnDeviceAdded), one taken away is no longer present
 * (OnDeviceStateChanged DEVICE_STATE_NOTPRESENT). Wine listed a stand-in "PulseAudio
 * Output" as the default, whose ID never changed.
 *
 * The gate runs a private PipeWire with null sinks "sgnull" (the default) and
 * "sgnull2" (SGnull2); C:\where.sh prints the sinks the sound server has this
 * process's streams on; C:\plug.sh and C:\unplug.sh add and remove "sgnull3".
 *
 * Prints name=value lines; see test/endpoints-gate.sh.
 *
 * SPDX-License-Identifier: LGPL-2.1-or-later
 */
#define COBJMACROS
#define CONST_VTABLE
#include <windows.h>
#include <initguid.h>
#include <mmdeviceapi.h>
#include <audioclient.h>
#include <functiondiscoverykeys_devpkey.h>
#include <stdio.h>

static void say(const char *name, int ok, const char *fmt, ...)
{
    char buf[1024];
    va_list args;
    va_start(args, fmt);
    vsnprintf(buf, sizeof(buf), fmt, args);
    va_end(args);
    printf("%s=%d %s\n", name, ok ? 1 : 0, buf);
    fflush(stdout);
}

static void unix_cmd(const char *script)
{
    char line[2048];
    STARTUPINFOA si = {sizeof(si)};
    PROCESS_INFORMATION pi;
    snprintf(line, sizeof(line), "C:\\windows\\system32\\start.exe /wait /unix /bin/sh -c \"sh $WINEPREFIX/drive_c/%s\"", script);
    if (CreateProcessA(NULL, line, NULL, NULL, FALSE, CREATE_NO_WINDOW, NULL, NULL, &si, &pi))
    {
        WaitForSingleObject(pi.hProcess, 15000);
        CloseHandle(pi.hProcess); CloseHandle(pi.hThread);
    }
}

static void pactl(const char *args)
{
    char line[2048];
    STARTUPINFOA si = {sizeof(si)};
    PROCESS_INFORMATION pi;
    snprintf(line, sizeof(line), "C:\\windows\\system32\\start.exe /wait /unix /usr/bin/pactl %s", args);
    if (CreateProcessA(NULL, line, NULL, NULL, FALSE, CREATE_NO_WINDOW, NULL, NULL, &si, &pi))
    {
        WaitForSingleObject(pi.hProcess, 15000);
        CloseHandle(pi.hProcess); CloseHandle(pi.hThread);
    }
}

/* the sinks this process's streams are on, sorted ("sgnull sgnull2") */
static const char *where(void)
{
    static char buf[256];
    FILE *f;
    size_t n = 0;
    DWORD t0 = GetTickCount();
    DeleteFileA("C:\\where.txt");
    unix_cmd("where.sh");
    buf[0] = 0;
    while (GetFileAttributesA("C:\\where.txt") == INVALID_FILE_ATTRIBUTES && GetTickCount() - t0 < 8000) Sleep(50);
    if ((f = fopen("C:\\where.txt", "rb")))
    {
        n = fread(buf, 1, sizeof(buf) - 1, f);
        buf[n] = 0;
        fclose(f);
    }
    while (n && (buf[n - 1] == '\n' || buf[n - 1] == ' ')) buf[--n] = 0;
    return buf;
}

static CRITICAL_SECTION cs;
static volatile LONG def_changes, added, gone;
static WCHAR def_id[256], added_id[256], gone_id[256];
static HRESULT WINAPI nc_QueryInterface(IMMNotificationClient *iface, REFIID iid, void **out) { *out = iface; return S_OK; }
static ULONG WINAPI nc_AddRef(IMMNotificationClient *iface) { return 2; }
static ULONG WINAPI nc_Release(IMMNotificationClient *iface) { return 1; }
static HRESULT WINAPI nc_OnDeviceStateChanged(IMMNotificationClient *iface, LPCWSTR id, DWORD state)
{
    if (wcsncmp(id, L"{0.0.0.", 7)) return S_OK;   /* outputs only */
    if (state == DEVICE_STATE_NOTPRESENT || state == DEVICE_STATE_UNPLUGGED)
    {
        EnterCriticalSection(&cs); lstrcpynW(gone_id, id, 256); LeaveCriticalSection(&cs);
        InterlockedIncrement(&gone);
    }
    return S_OK;
}
static HRESULT WINAPI nc_OnDeviceAdded(IMMNotificationClient *iface, LPCWSTR id)
{
    if (wcsncmp(id, L"{0.0.0.", 7)) return S_OK;   /* outputs only */
    EnterCriticalSection(&cs); lstrcpynW(added_id, id, 256); LeaveCriticalSection(&cs);
    InterlockedIncrement(&added);
    return S_OK;
}
static HRESULT WINAPI nc_OnDeviceRemoved(IMMNotificationClient *iface, LPCWSTR id) { return S_OK; }
static HRESULT WINAPI nc_OnDefaultDeviceChanged(IMMNotificationClient *iface, EDataFlow flow, ERole role, LPCWSTR id)
{
    if (flow == eRender && role == eConsole)
    {
        EnterCriticalSection(&cs); lstrcpynW(def_id, id ? id : L"", 256); LeaveCriticalSection(&cs);
        InterlockedIncrement(&def_changes);
    }
    return S_OK;
}
static HRESULT WINAPI nc_OnPropertyValueChanged(IMMNotificationClient *iface, LPCWSTR id, const PROPERTYKEY key) { return S_OK; }
static const IMMNotificationClientVtbl nc_vtbl = { nc_QueryInterface, nc_AddRef, nc_Release, nc_OnDeviceStateChanged,
    nc_OnDeviceAdded, nc_OnDeviceRemoved, nc_OnDefaultDeviceChanged, nc_OnPropertyValueChanged };
static IMMNotificationClient client = { &nc_vtbl };

static int wait_for(volatile LONG *counter, LONG want, DWORD ms)
{
    DWORD t0 = GetTickCount();
    while (*counter < want && GetTickCount() - t0 < ms) Sleep(20);
    return *counter >= want;
}

static IMMDeviceEnumerator *mmde;

static void friendly(IMMDevice *dev, WCHAR *out, int len)
{
    IPropertyStore *ps;
    PROPVARIANT pv;
    out[0] = 0;
    if (FAILED(IMMDevice_OpenPropertyStore(dev, STGM_READ, &ps))) return;
    PropVariantInit(&pv);
    if (SUCCEEDED(IPropertyStore_GetValue(ps, &PKEY_Device_FriendlyName, &pv)) && pv.vt == VT_LPWSTR)
        lstrcpynW(out, pv.pwszVal, len);
    PropVariantClear(&pv);
    IPropertyStore_Release(ps);
    /* Windows' friendly name is "<form factor> (<the device's own name>)" -- "Speakers (Realtek(R) Audio)",
     * as Wine 12 names them: the device's own name is the part in the brackets (winestack1 2026-12-22) */
    {
        int n = lstrlenW(out);
        static const WCHAR *const kinds[] = { L"Speakers (", L"Headphones (", L"Microphone (" };
        unsigned int k;
        for (k = 0; k < sizeof(kinds) / sizeof(kinds[0]); k++)
        {
            int m = lstrlenW(kinds[k]);
            if (n > m && !wcsncmp(out, kinds[k], m) && out[n - 1] == ')')
            {
                memmove(out, out + m, (n - m - 1) * sizeof(WCHAR));
                out[n - m - 1] = 0;
                break;
            }
        }
    }
}

/* the active outputs: "name|name|" and the ID of the one named want (or NULL) */
static void list(char *names, int len, const WCHAR *want, WCHAR *want_id)
{
    IMMDeviceCollection *coll;
    UINT count = 0, i;
    names[0] = 0;
    if (want_id) want_id[0] = 0;
    if (FAILED(IMMDeviceEnumerator_EnumAudioEndpoints(mmde, eRender, DEVICE_STATE_ACTIVE, &coll))) return;
    IMMDeviceCollection_GetCount(coll, &count);
    for (i = 0; i < count; i++)
    {
        IMMDevice *dev;
        WCHAR name[256], *id;
        char a[256];
        if (FAILED(IMMDeviceCollection_Item(coll, i, &dev))) continue;
        friendly(dev, name, 256);
        WideCharToMultiByte(CP_UTF8, 0, name, -1, a, sizeof(a), NULL, NULL);
        strncat(names, a, len - strlen(names) - 2);
        strcat(names, "|");
        if (want && want_id && !lstrcmpW(name, want) && SUCCEEDED(IMMDevice_GetId(dev, &id)))
        {
            lstrcpynW(want_id, id, 256);
            CoTaskMemFree(id);
        }
        IMMDevice_Release(dev);
    }
    IMMDeviceCollection_Release(coll);
}

static void default_out(WCHAR *id, WCHAR *name)
{
    IMMDevice *dev;
    WCHAR *s;
    id[0] = name[0] = 0;
    if (FAILED(IMMDeviceEnumerator_GetDefaultAudioEndpoint(mmde, eRender, eConsole, &dev))) return;
    if (SUCCEEDED(IMMDevice_GetId(dev, &s))) { lstrcpynW(id, s, 256); CoTaskMemFree(s); }
    friendly(dev, name, 256);
    IMMDevice_Release(dev);
}

static IAudioClient *play_on(IMMDevice *dev)
{
    IAudioClient *ac = NULL;
    WAVEFORMATEX *fmt;
    if (FAILED(IMMDevice_Activate(dev, &IID_IAudioClient, CLSCTX_ALL, NULL, (void **)&ac))) return NULL;
    IAudioClient_GetMixFormat(ac, &fmt);
    IAudioClient_Initialize(ac, AUDCLNT_SHAREMODE_SHARED, 0, 2000000, 0, fmt, NULL);
    IAudioClient_Start(ac);
    return ac;
}

int main(void)
{
    WCHAR id0[256], name0[256], id_null[256], id_null2[256], id_null3[256], id[256], name[256];
    char names[2048];
    IMMDevice *dev, *dev2;
    IAudioClient *a, *b;
    LONG before;
    const char *w;
    HRESULT hr;

    InitializeCriticalSection(&cs);
    CoInitializeEx(NULL, COINIT_MULTITHREADED);
    CoCreateInstance(&CLSID_MMDeviceEnumerator, NULL, CLSCTX_INPROC_SERVER, &IID_IMMDeviceEnumerator, (void **)&mmde);

    /* the list: the server's devices by their names, no stand-in */
    list(names, sizeof(names), L"SGnull2", id_null2);
    say("real_names", strstr(names, "SGnull2|") && !strstr(names, "PulseAudio"), "outputs: %s", names);
    default_out(id0, name0);
    list(names, sizeof(names), name0, id_null);
    say("default_real", id0[0] && !lstrcmpW(id0, id_null) && lstrcmpW(name0, L"PulseAudio Output") && lstrcmpW(id0, id_null2),
        "default output %ls (%ls), the listed device of that name %ls", name0, id0, id_null);
    hr = IMMDeviceEnumerator_GetDevice(mmde, id0, &dev);
    say("getdevice", hr == S_OK, "GetDevice(default ID) %#lx", hr);

    hr = IMMDeviceEnumerator_RegisterEndpointNotificationCallback(mmde, &client);
    Sleep(1000);
    /* a stream of the default device and one of SGnull2, chosen by the program */
    a = play_on(dev);
    IMMDeviceEnumerator_GetDevice(mmde, id_null2, &dev2);
    b = dev2 ? play_on(dev2) : NULL;
    Sleep(800);
    w = where();
    say("streams", a && b && !strcmp(w, "sgnull sgnull2"), "streams on: '%s'", w);

    /* the person picks SGnull2 */
    pactl("set-default-sink sgnull2");
    wait_for(&def_changes, 1, 5000);
    Sleep(300);
    EnterCriticalSection(&cs); lstrcpynW(id, def_id, 256); LeaveCriticalSection(&cs);
    say("told_new_id", def_changes >= 1 && !lstrcmpW(id, id_null2), "OnDefaultDeviceChanged %ld time(s), ID %ls (SGnull2's %ls)",
        def_changes, id, id_null2);
    default_out(id, name);
    say("default_moved", !lstrcmpW(id, id_null2) && !lstrcmpW(name, L"SGnull2"), "default output now %ls (%ls)", name, id);
    Sleep(1500);
    w = where();
    say("stream_follows", !strcmp(w, "sgnull2 sgnull2"), "streams on: '%s' (the default device's moved with it)", w);

    /* and back: the stream of the default device goes back, the chosen one stays */
    before = def_changes;
    pactl("set-default-sink sgnull");
    wait_for(&def_changes, before + 1, 5000);
    Sleep(1500);
    w = where();
    say("chosen_stays", !strcmp(w, "sgnull sgnull2"), "streams on: '%s'", w);
    if (a) { IAudioClient_Stop(a); IAudioClient_Release(a); }
    if (b) { IAudioClient_Stop(b); IAudioClient_Release(b); }

    /* a device plugged in, then taken away */
    unix_cmd("plug.sh");
    wait_for(&added, 1, 5000);
    Sleep(300);
    list(names, sizeof(names), L"SGnull3", id_null3);
    EnterCriticalSection(&cs); lstrcpynW(id, added_id, 256); LeaveCriticalSection(&cs);
    say("added", added >= 1 && id_null3[0] && !lstrcmpW(id, id_null3), "OnDeviceAdded %ld (%ls); outputs: %s", added, id, names);
    unix_cmd("unplug.sh");
    wait_for(&gone, 1, 5000);
    Sleep(300);
    list(names, sizeof(names), NULL, NULL);
    EnterCriticalSection(&cs); lstrcpynW(id, gone_id, 256); LeaveCriticalSection(&cs);
    say("removed", gone >= 1 && !lstrcmpW(id, id_null3) && !strstr(names, "SGnull3"),
        "OnDeviceStateChanged(NOTPRESENT) %ld (%ls); outputs: %s", gone, id, names);

    fflush(stdout);
    TerminateProcess(GetCurrentProcess(), 0);
    return 0;
}
