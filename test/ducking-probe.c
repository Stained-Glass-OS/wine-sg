/* ducking-probe: other programs' sound is lowered while a communications stream is open
 * (patches/sg/9717).
 *
 *   ducking-probe.exe music SECONDS [optout]   a 1 kHz tone on the default output (eConsole),
 *                                              optout: IAudioSessionControl2::SetDuckingPreference(TRUE)
 *   ducking-probe.exe call SECONDS role|category
 *       a communications stream (silence) for SECONDS: role = on the device
 *       GetDefaultAudioEndpoint(eRender, eCommunications) gives; category = on the eConsole
 *       device with IAudioClient2::SetClientProperties(AudioCategory_Communications)
 *
 * music also registers an IAudioVolumeDuckNotification for its session and prints
 * "duck N" / "unduck" when told.
 * Prints "playing" once its stream runs. See test/ducking-gate.sh.
 *
 * SPDX-License-Identifier: LGPL-2.1-or-later
 */
#define COBJMACROS
#define CONST_VTABLE
#include <windows.h>
#include <initguid.h>
#include <mmdeviceapi.h>
#include <audioclient.h>
#include <audiopolicy.h>
#include <stdio.h>
#include <string.h>
#include <math.h>

static HRESULT WINAPI dn_QueryInterface(IAudioVolumeDuckNotification *iface, REFIID iid, void **out) { *out = iface; return S_OK; }
static ULONG WINAPI dn_AddRef(IAudioVolumeDuckNotification *iface) { return 2; }
static ULONG WINAPI dn_Release(IAudioVolumeDuckNotification *iface) { return 1; }
static HRESULT WINAPI dn_OnVolumeDuckNotification(IAudioVolumeDuckNotification *iface, LPCWSTR id, UINT32 count)
{ printf("duck %u\n", count); fflush(stdout); return S_OK; }
static HRESULT WINAPI dn_OnVolumeUnduckNotification(IAudioVolumeDuckNotification *iface, LPCWSTR id)
{ printf("unduck\n"); fflush(stdout); return S_OK; }
static const IAudioVolumeDuckNotificationVtbl dn_vtbl = { dn_QueryInterface, dn_AddRef, dn_Release,
    dn_OnVolumeDuckNotification, dn_OnVolumeUnduckNotification };
static IAudioVolumeDuckNotification duck_sink = { &dn_vtbl };

int main(int argc, char **argv)
{
    IMMDeviceEnumerator *e;
    IMMDevice *d;
    IAudioClient *ac;
    IAudioClient2 *ac2;
    IAudioRenderClient *rc;
    WAVEFORMATEX *f;
    UINT32 frames, pad, i, c;
    BYTE *data;
    double ph = 0;
    BOOL music, tone;
    int secs;
    DWORD t0;
    HRESULT hr;

    if (argc < 3) return 2;
    music = !strcmp(argv[1], "music");
    secs = atoi(argv[2]);
    CoInitializeEx(NULL, COINIT_MULTITHREADED);
    CoCreateInstance(&CLSID_MMDeviceEnumerator, NULL, CLSCTX_ALL, &IID_IMMDeviceEnumerator, (void **)&e);
    hr = IMMDeviceEnumerator_GetDefaultAudioEndpoint(e, eRender,
            !music && argc > 3 && !strcmp(argv[3], "role") ? eCommunications : eConsole, &d);
    if (FAILED(hr)) { printf("no device %#lx\n", hr); return 1; }
    IMMDevice_Activate(d, &IID_IAudioClient, CLSCTX_ALL, NULL, (void **)&ac);
    if (!music && argc > 3 && !strcmp(argv[3], "category") &&
            SUCCEEDED(IAudioClient_QueryInterface(ac, &IID_IAudioClient2, (void **)&ac2)))
    {
        AudioClientProperties p = { sizeof(p) };
        p.eCategory = AudioCategory_Communications;
        hr = IAudioClient2_SetClientProperties(ac2, &p);
        printf("SetClientProperties %#lx\n", hr);
        IAudioClient2_Release(ac2);
    }
    IAudioClient_GetMixFormat(ac, &f);
    hr = IAudioClient_Initialize(ac, AUDCLNT_SHAREMODE_SHARED, 0, 2000000, 0, f, NULL);
    if (FAILED(hr)) { printf("Initialize %#lx\n", hr); return 1; }
    if (music && argc > 3 && !strcmp(argv[3], "optout"))
    {
        IAudioSessionControl *ctl;
        IAudioSessionControl2 *ctl2;
        if (SUCCEEDED(IAudioClient_GetService(ac, &IID_IAudioSessionControl, (void **)&ctl)) &&
                SUCCEEDED(IAudioSessionControl_QueryInterface(ctl, &IID_IAudioSessionControl2, (void **)&ctl2)))
            printf("SetDuckingPreference %#lx\n", IAudioSessionControl2_SetDuckingPreference(ctl2, TRUE));
    }
    if (music)
    {
        IAudioSessionManager2 *mgr;
        IAudioSessionControl *ctl;
        IAudioSessionControl2 *ctl2;
        WCHAR *sid = NULL;
        if (SUCCEEDED(IAudioClient_GetService(ac, &IID_IAudioSessionControl, (void **)&ctl)) &&
                SUCCEEDED(IAudioSessionControl_QueryInterface(ctl, &IID_IAudioSessionControl2, (void **)&ctl2)))
            IAudioSessionControl2_GetSessionInstanceIdentifier(ctl2, &sid);
        if (SUCCEEDED(IMMDevice_Activate(d, &IID_IAudioSessionManager2, CLSCTX_ALL, NULL, (void **)&mgr)))
            IAudioSessionManager2_RegisterDuckNotification(mgr, sid, &duck_sink);
    }
    IAudioClient_GetBufferSize(ac, &frames);
    IAudioClient_GetService(ac, &IID_IAudioRenderClient, (void **)&rc);
    IAudioClient_Start(ac);
    printf("playing\n");
    fflush(stdout);
    tone = music;
    t0 = GetTickCount();
    while (GetTickCount() - t0 < (DWORD)secs * 1000)
    {
        IAudioClient_GetCurrentPadding(ac, &pad);
        if (frames - pad && SUCCEEDED(IAudioRenderClient_GetBuffer(rc, frames - pad, &data)))
        {
            for (i = 0; i < frames - pad; i++, ph += 2 * 3.14159265 * 1000 / f->nSamplesPerSec)
                for (c = 0; c < f->nChannels; c++)
                    ((float *)data)[i * f->nChannels + c] = tone ? 0.5f * (float)sin(ph) : 0.0f;
            IAudioRenderClient_ReleaseBuffer(rc, frames - pad, 0);
        }
        Sleep(10);
    }
    IAudioClient_Stop(ac);
    IAudioClient_Release(ac);
    return 0;
}
