/* audioexit-probe: a program that played sound, or listened for device changes, exits
 * (patches/sg/9716).
 *
 *   audioexit-probe.exe MODES   n: register an IMMNotificationClient; s: play a stream on
 *                               the default output for 300 ms; then return from main
 *
 * Prints "returning" before main returns; test/audioexit-gate.sh times the exit.
 *
 * SPDX-License-Identifier: LGPL-2.1-or-later
 */
#define COBJMACROS
#define CONST_VTABLE
#include <windows.h>
#include <initguid.h>
#include <mmdeviceapi.h>
#include <audioclient.h>
#include <stdio.h>
static HRESULT WINAPI nc_QueryInterface(IMMNotificationClient *iface, REFIID iid, void **out) { *out = iface; return S_OK; }
static ULONG WINAPI nc_AddRef(IMMNotificationClient *iface) { return 2; }
static ULONG WINAPI nc_Release(IMMNotificationClient *iface) { return 1; }
static HRESULT WINAPI nc_a(IMMNotificationClient *iface, LPCWSTR id, DWORD state) { return S_OK; }
static HRESULT WINAPI nc_b(IMMNotificationClient *iface, LPCWSTR id) { return S_OK; }
static HRESULT WINAPI nc_d(IMMNotificationClient *iface, EDataFlow flow, ERole role, LPCWSTR id) { return S_OK; }
static HRESULT WINAPI nc_e(IMMNotificationClient *iface, LPCWSTR id, const PROPERTYKEY key) { return S_OK; }
static const IMMNotificationClientVtbl nc_vtbl = { nc_QueryInterface, nc_AddRef, nc_Release, nc_a, nc_b, nc_b, nc_d, nc_e };
static IMMNotificationClient client = { &nc_vtbl };
int main(int argc, char **argv)
{
    IMMDeviceEnumerator *mmde;
    IMMDevice *dev; IAudioClient *ac = NULL; WAVEFORMATEX *fmt;
    CoInitializeEx(NULL, COINIT_MULTITHREADED);
    CoCreateInstance(&CLSID_MMDeviceEnumerator, NULL, CLSCTX_INPROC_SERVER, &IID_IMMDeviceEnumerator, (void **)&mmde);
    if (argc > 1 && strchr(argv[1], 'n')) IMMDeviceEnumerator_RegisterEndpointNotificationCallback(mmde, &client);
    if (argc > 1 && strchr(argv[1], 's')) {
        IMMDeviceEnumerator_GetDefaultAudioEndpoint(mmde, eRender, eConsole, &dev);
        IMMDevice_Activate(dev, &IID_IAudioClient, CLSCTX_ALL, NULL, (void **)&ac);
        IAudioClient_GetMixFormat(ac, &fmt);
        IAudioClient_Initialize(ac, AUDCLNT_SHAREMODE_SHARED, 0, 2000000, 0, fmt, NULL);
        IAudioClient_Start(ac); Sleep(300); IAudioClient_Stop(ac); IAudioClient_Release(ac);
    }
    Sleep(500);
    if (argc > 1 && strchr(argv[1], 'n')) IMMDeviceEnumerator_UnregisterEndpointNotificationCallback(mmde, &client);
    IMMDeviceEnumerator_Release(mmde);
    CoUninitialize();
    printf("returning\n"); fflush(stdout);
    return 0;
}
