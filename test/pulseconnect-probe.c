/* pulseconnect-probe.c (wine-sg 8807): as SDL's WASAPI backend opens a device (Teeworlds):
 * register an endpoint notification client (the session volume thread connects to the sound
 * server then), and at once activate the default render device's IAudioClient and Initialize it
 * (shared, event callback), after argv[1] microseconds (0 by default). Prints "INIT 0x<hr>";
 * 0 is S_OK. */
#define COBJMACROS
#define CINTERFACE
#include <windows.h>
#include <initguid.h>
#include <mmdeviceapi.h>
#include <audioclient.h>
#include <stdio.h>
#include <stdlib.h>

static HRESULT STDMETHODCALLTYPE nc_qi(IMMNotificationClient *iface, REFIID riid, void **out)
{
    if (IsEqualIID(riid, &IID_IUnknown) || IsEqualIID(riid, &IID_IMMNotificationClient)) { *out = iface; return S_OK; }
    *out = NULL; return E_NOINTERFACE;
}
static ULONG STDMETHODCALLTYPE nc_addref(IMMNotificationClient *iface) { return 2; }
static ULONG STDMETHODCALLTYPE nc_release(IMMNotificationClient *iface) { return 1; }
static HRESULT STDMETHODCALLTYPE nc_state(IMMNotificationClient *i, LPCWSTR id, DWORD s) { return S_OK; }
static HRESULT STDMETHODCALLTYPE nc_added(IMMNotificationClient *i, LPCWSTR id) { return S_OK; }
static HRESULT STDMETHODCALLTYPE nc_removed(IMMNotificationClient *i, LPCWSTR id) { return S_OK; }
static HRESULT STDMETHODCALLTYPE nc_default(IMMNotificationClient *i, EDataFlow f, ERole r, LPCWSTR id) { return S_OK; }
static HRESULT STDMETHODCALLTYPE nc_prop(IMMNotificationClient *i, LPCWSTR id, const PROPERTYKEY k) { return S_OK; }
static IMMNotificationClientVtbl nc_vtbl = { nc_qi, nc_addref, nc_release, nc_state, nc_added, nc_removed, nc_default, nc_prop };
static IMMNotificationClient nc = { &nc_vtbl };

int main(int argc, char **argv)
{
    LARGE_INTEGER freq, start, now;
    long long wait_us = argc > 1 ? atoll(argv[1]) : 0;
    IMMDeviceEnumerator *en;
    IMMDevice *dev;
    IAudioClient *client;
    WAVEFORMATEX *fmt;
    HRESULT hr;

    CoInitializeEx(NULL, COINIT_MULTITHREADED);
    hr = CoCreateInstance(&CLSID_MMDeviceEnumerator, NULL, CLSCTX_ALL, &IID_IMMDeviceEnumerator, (void **)&en);
    if (FAILED(hr)) { printf("ENUM 0x%08lx\n", hr); return 1; }
    IMMDeviceEnumerator_RegisterEndpointNotificationCallback(en, &nc);
    QueryPerformanceFrequency(&freq);
    QueryPerformanceCounter(&start);
    do QueryPerformanceCounter(&now); while ((now.QuadPart - start.QuadPart) * 1000000 / freq.QuadPart < wait_us);
    hr = IMMDeviceEnumerator_GetDefaultAudioEndpoint(en, eRender, eConsole, &dev);
    if (FAILED(hr)) { printf("DEFAULT 0x%08lx\n", hr); return 1; }
    hr = IMMDevice_Activate(dev, &IID_IAudioClient, CLSCTX_ALL, NULL, (void **)&client);
    if (FAILED(hr)) { printf("ACTIVATE 0x%08lx\n", hr); return 1; }
    IAudioClient_GetMixFormat(client, &fmt);
    hr = IAudioClient_Initialize(client, AUDCLNT_SHAREMODE_SHARED, AUDCLNT_STREAMFLAGS_EVENTCALLBACK, 26666, 0, fmt, NULL);
    printf("INIT 0x%08lx\n", hr);
    fflush(stdout);
    IAudioClient_Release(client);
    IMMDeviceEnumerator_UnregisterEndpointNotificationCallback(en, &nc);
    return 0;
}
