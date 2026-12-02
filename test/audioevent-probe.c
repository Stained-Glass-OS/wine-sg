/* audioevent-probe: an event-driven shared stream whose program closes its event handle
 * (test/audioevent-gate.sh, patches/sg/8761). With strict handle checks on, as Chrome's
 * sandboxed audio service has them:
 *   closed   SetEventHandle(ev), CloseHandle(ev), Start, play 0.5 s, Stop, Release -> "DONE closed"
 *   kept     SetEventHandle(ev), Start: the event is signalled each period -> "SIGNALS n", Release -> "DONE kept"
 *   reused   SetEventHandle(ev), CloseHandle(ev), another event made (it gets the same handle value:
 *            "REUSED 1"), Start: is the other event signalled? -> "OTHER n", "DONE reused"
 * A crash in between prints nothing after "STARTED". */
#define COBJMACROS
#define CONST_VTABLE
#include <windows.h>
#include <initguid.h>
#include <mmdeviceapi.h>
#include <audioclient.h>
#include <stdio.h>

int main(int argc, char **argv)
{
    PROCESS_MITIGATION_STRICT_HANDLE_CHECK_POLICY strict = { 0 };
    IMMDeviceEnumerator *en;
    IMMDevice *dev;
    IAudioClient *ac;
    WAVEFORMATEX *fmt;
    HANDLE ev;
    HRESULT hr;
    int kept = argc > 1 && !strcmp(argv[1], "kept"), reused = argc > 1 && !strcmp(argv[1], "reused"), n = 0, i;
    HANDLE other = NULL;

    strict.RaiseExceptionOnInvalidHandleReference = 1;
    strict.HandleExceptionsPermanentlyEnabled = 1;
    if (!SetProcessMitigationPolicy(ProcessStrictHandleCheckPolicy, &strict, sizeof(strict)))
        printf("NOSTRICT %lu\n", GetLastError());
    CoInitializeEx(NULL, COINIT_MULTITHREADED);
    if (FAILED(hr = CoCreateInstance(&CLSID_MMDeviceEnumerator, NULL, CLSCTX_ALL, &IID_IMMDeviceEnumerator, (void **)&en)) ||
        FAILED(hr = IMMDeviceEnumerator_GetDefaultAudioEndpoint(en, eRender, eConsole, &dev)) ||
        FAILED(hr = IMMDevice_Activate(dev, &IID_IAudioClient, CLSCTX_ALL, NULL, (void **)&ac)) ||
        FAILED(hr = IAudioClient_GetMixFormat(ac, &fmt)) ||
        FAILED(hr = IAudioClient_Initialize(ac, AUDCLNT_SHAREMODE_SHARED, AUDCLNT_STREAMFLAGS_EVENTCALLBACK, 0, 0, fmt, NULL)))
    {
        printf("SETUP %08lx\n", hr);
        return 1;
    }
    ev = CreateEventW(NULL, FALSE, FALSE, NULL);
    if (FAILED(hr = IAudioClient_SetEventHandle(ac, ev)))
    {
        printf("SETEVENT %08lx\n", hr);
        return 1;
    }
    if (!kept) CloseHandle(ev);
    if (reused)
    {
        other = CreateEventW(NULL, FALSE, FALSE, NULL);
        printf("REUSED %d\n", other == ev);
    }
    IAudioClient_Start(ac);
    printf("STARTED\n");
    fflush(stdout);
    if (kept)
    {
        for (i = 0; i < 50; i++) if (WaitForSingleObject(ev, 100) == WAIT_OBJECT_0) n++;
        printf("SIGNALS %d\n", n);
    }
    else if (reused)
    {
        for (i = 0; i < 20; i++) if (WaitForSingleObject(other, 100) == WAIT_OBJECT_0) n++;
        printf("OTHER %d\n", n);
    }
    else Sleep(500);
    IAudioClient_Stop(ac);
    IAudioClient_Release(ac);
    Sleep(300);
    printf("DONE %s\n", kept ? "kept" : reused ? "reused" : "closed");
    fflush(stdout);
    return 0;
}
