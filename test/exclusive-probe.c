/* exclusive-probe: WASAPI exclusive mode (patches/sg/9715).
 *
 * Windows lets a program take an output exclusively by default ("Allow applications
 * to take exclusive control of this device"): foobar2000's and MusicBee's WASAPI
 * output, Tidal and others ask IsFormatSupported(AUDCLNT_SHAREMODE_EXCLUSIVE) for the
 * file's own format, then Initialize exclusively, event driven with a buffer of one
 * period that they fill whole at each event. While one program has the device,
 * another's exclusive or shared Initialize fails with AUDCLNT_E_DEVICE_IN_USE (in any
 * process). Wine refused exclusive mode everywhere (AUDCLNT_E_EXCLUSIVE_MODE_NOT_ALLOWED
 * from winepulse, AUDCLNT_E_DEVICE_IN_USE for every event-driven exclusive stream).
 *
 *   exclusive-probe.exe           the checks (name=value lines; test/exclusive-gate.sh)
 *   exclusive-probe.exe shared    one shared Initialize on the default output: prints hr=0x...
 *
 * C:\rec.sh records the default output's monitor for a second into C:\rec.raw (s16 mono);
 * C:\spec.sh writes the sound server's view of this process's streams to C:\spec.txt.
 *
 * SPDX-License-Identifier: LGPL-2.1-or-later
 */
#define COBJMACROS
#define CONST_VTABLE
#include <windows.h>
#include <initguid.h>
#include <mmdeviceapi.h>
#include <audioclient.h>
#include <mmreg.h>
#include <ks.h>
#include <ksmedia.h>
#include <stdio.h>
#include <math.h>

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

static HANDLE run(const char *cmdline)
{
    STARTUPINFOA si = {sizeof(si)};
    PROCESS_INFORMATION pi;
    char line[1024];
    lstrcpynA(line, cmdline, sizeof(line));
    if (!CreateProcessA(NULL, line, NULL, NULL, FALSE, CREATE_NO_WINDOW, NULL, NULL, &si, &pi)) return NULL;
    CloseHandle(pi.hThread);
    return pi.hProcess;
}

static void unix_script(const char *script, BOOL wait)
{
    char line[512];
    HANDLE h;
    snprintf(line, sizeof(line), "C:\\windows\\system32\\start.exe /wait /unix /bin/sh -c \"sh $WINEPREFIX/drive_c/%s\"", script);
    if ((h = run(line)))
    {
        if (wait) WaitForSingleObject(h, 15000);
        CloseHandle(h);
    }
}

static char *read_file(const char *path, DWORD wait_ms)
{
    DWORD t0 = GetTickCount(), n;
    HANDLE h;
    char *buf;
    while (GetFileAttributesA(path) == INVALID_FILE_ATTRIBUTES && GetTickCount() - t0 < wait_ms) Sleep(50);
    h = CreateFileA(path, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL);
    if (h == INVALID_HANDLE_VALUE) return NULL;
    n = GetFileSize(h, NULL);
    buf = calloc(1, n + 1);
    ReadFile(h, buf, n, &n, NULL);
    CloseHandle(h);
    return buf;
}

static const GUID sub_pcm = {0x00000001, 0x0000, 0x0010, {0x80, 0x00, 0x00, 0xaa, 0x00, 0x38, 0x9b, 0x71}};
static const GUID sub_float = {0x00000003, 0x0000, 0x0010, {0x80, 0x00, 0x00, 0xaa, 0x00, 0x38, 0x9b, 0x71}};

static WAVEFORMATEXTENSIBLE make_fmt(WORD bits, WORD valid, DWORD rate, WORD channels, BOOL is_float, BOOL ext)
{
    WAVEFORMATEXTENSIBLE f;
    memset(&f, 0, sizeof(f));
    f.Format.wFormatTag = ext ? WAVE_FORMAT_EXTENSIBLE : (is_float ? WAVE_FORMAT_IEEE_FLOAT : WAVE_FORMAT_PCM);
    f.Format.nChannels = channels;
    f.Format.nSamplesPerSec = rate;
    f.Format.wBitsPerSample = bits;
    f.Format.nBlockAlign = channels * bits / 8;
    f.Format.nAvgBytesPerSec = rate * f.Format.nBlockAlign;
    if (ext)
    {
        f.Format.cbSize = sizeof(f) - sizeof(WAVEFORMATEX);
        f.Samples.wValidBitsPerSample = valid;
        f.dwChannelMask = channels == 2 ? KSAUDIO_SPEAKER_STEREO : channels == 6 ? KSAUDIO_SPEAKER_5POINT1 : SPEAKER_FRONT_CENTER;
        f.SubFormat = is_float ? sub_float : sub_pcm;
    }
    return f;
}

static IMMDeviceEnumerator *mmde;
static IMMDevice *dev;

static IAudioClient *client(IMMDevice *d)
{
    IAudioClient *ac = NULL;
    IMMDevice_Activate(d, &IID_IAudioClient, CLSCTX_ALL, NULL, (void **)&ac);
    return ac;
}

static HRESULT shared_init(IMMDevice *d, IAudioClient **out)
{
    IAudioClient *ac = client(d);
    WAVEFORMATEX *mix;
    HRESULT hr;
    if (!ac) return E_FAIL;
    IAudioClient_GetMixFormat(ac, &mix);
    hr = IAudioClient_Initialize(ac, AUDCLNT_SHAREMODE_SHARED, 0, 2000000, 0, mix, NULL);
    CoTaskMemFree(mix);
    if (out && SUCCEEDED(hr)) *out = ac;
    else IAudioClient_Release(ac);
    return hr;
}

int main(int argc, char **argv)
{
    WAVEFORMATEXTENSIBLE f16, f24in32, ffloat, f8, f6ch, fodd, f24;
    WAVEFORMATEX *closest = (WAVEFORMATEX *)1;
    REFERENCE_TIME def_period = 0, min_period = 0;
    IAudioClient *ac, *ac2, *sh = NULL;
    IAudioRenderClient *render = NULL;
    IMMDevice *dev2 = NULL;
    IMMDeviceCollection *coll;
    UINT32 frames = 0, i, n;
    HANDLE event, child;
    int events = 0, misses = 0, bad = 0;
    double phase = 0;
    char line[256], *txt;
    HRESULT hr, hr2;
    DWORD t0, code = 0;

    CoInitializeEx(NULL, COINIT_MULTITHREADED);
    CoCreateInstance(&CLSID_MMDeviceEnumerator, NULL, CLSCTX_INPROC_SERVER, &IID_IMMDeviceEnumerator, (void **)&mmde);
    IMMDeviceEnumerator_GetDefaultAudioEndpoint(mmde, eRender, eConsole, &dev);

    if (argc > 1 && !strcmp(argv[1], "shared"))
    {
        hr = shared_init(dev, NULL);
        printf("hr=0x%08lx\n", hr);
        fflush(stdout);
        TerminateProcess(GetCurrentProcess(), 0);
    }

    /* --- the formats a device takes exclusively ------------------------------------------ */
    ac = client(dev);
    f16 = make_fmt(16, 16, 48000, 2, FALSE, FALSE);
    f24in32 = make_fmt(32, 24, 44100, 2, FALSE, TRUE);
    f24 = make_fmt(24, 24, 96000, 2, FALSE, TRUE);
    ffloat = make_fmt(32, 32, 48000, 2, TRUE, TRUE);
    f8 = make_fmt(8, 8, 48000, 2, FALSE, FALSE);
    f6ch = make_fmt(16, 16, 48000, 6, FALSE, TRUE);
    fodd = make_fmt(16, 16, 12345, 2, FALSE, FALSE);
    hr = IAudioClient_IsFormatSupported(ac, AUDCLNT_SHAREMODE_EXCLUSIVE, &f16.Format, &closest);
    say("fmt16", hr == S_OK && !closest, "16-bit 48 kHz stereo PCM: %#lx (closest %p)", hr, closest);
    hr = IAudioClient_IsFormatSupported(ac, AUDCLNT_SHAREMODE_EXCLUSIVE, &f24in32.Format, NULL);
    hr2 = IAudioClient_IsFormatSupported(ac, AUDCLNT_SHAREMODE_EXCLUSIVE, &f24.Format, NULL);
    say("fmt24", hr == S_OK && hr2 == S_OK, "24 in 32 bits 44.1 kHz %#lx, packed 24 96 kHz %#lx", hr, hr2);
    hr = IAudioClient_IsFormatSupported(ac, AUDCLNT_SHAREMODE_EXCLUSIVE, &ffloat.Format, NULL);
    say("fmtfloat", hr == S_OK, "32-bit float: %#lx", hr);
    hr = IAudioClient_IsFormatSupported(ac, AUDCLNT_SHAREMODE_EXCLUSIVE, &f8.Format, NULL);
    hr2 = IAudioClient_IsFormatSupported(ac, AUDCLNT_SHAREMODE_EXCLUSIVE, &f6ch.Format, NULL);
    say("fmt_refused", hr == AUDCLNT_E_UNSUPPORTED_FORMAT && hr2 == AUDCLNT_E_UNSUPPORTED_FORMAT,
        "8-bit %#lx, 5.1 on a stereo device %#lx (want AUDCLNT_E_UNSUPPORTED_FORMAT)", hr, hr2);
    hr = IAudioClient_IsFormatSupported(ac, AUDCLNT_SHAREMODE_EXCLUSIVE, &fodd.Format, NULL);
    say("fmt_rate", hr == AUDCLNT_E_UNSUPPORTED_FORMAT, "12345 Hz: %#lx", hr);
    hr = IAudioClient_Initialize(ac, AUDCLNT_SHAREMODE_EXCLUSIVE, 0, 1000000, 0, &f8.Format, NULL);
    say("init_refused", hr == AUDCLNT_E_UNSUPPORTED_FORMAT, "Initialize exclusive with 8-bit: %#lx", hr);
    IAudioClient_Release(ac);

    /* --- event driven, a buffer of one period, filled whole at every event ----------------- */
    ac = client(dev);
    IAudioClient_GetDevicePeriod(ac, &def_period, &min_period);
    hr = IAudioClient_Initialize(ac, AUDCLNT_SHAREMODE_EXCLUSIVE, AUDCLNT_STREAMFLAGS_EVENTCALLBACK,
                                 def_period, def_period, &f16.Format, NULL);
    IAudioClient_GetBufferSize(ac, &frames);
    say("init_event", hr == S_OK && frames == (UINT32)(def_period * 48000 / 10000000),
        "Initialize exclusive event driven, period %lld (min %lld): %#lx, buffer %u frames", def_period, min_period, hr, frames);
    event = CreateEventW(NULL, FALSE, FALSE, NULL);
    IAudioClient_SetEventHandle(ac, event);
    IAudioClient_GetService(ac, &IID_IAudioRenderClient, (void **)&render);
    if (hr == S_OK && render)
    {
        BYTE *data;
        if (SUCCEEDED(IAudioRenderClient_GetBuffer(render, frames, &data)))
        {
            memset(data, 0, frames * 4);
            IAudioRenderClient_ReleaseBuffer(render, frames, 0);
        }
        IAudioClient_Start(ac);
        DeleteFileA("C:\\rec.raw");
        unix_script("rec.sh", FALSE);
        t0 = GetTickCount();
        while (GetTickCount() - t0 < 2500)
        {
            if (WaitForSingleObject(event, 500) != WAIT_OBJECT_0) { misses++; continue; }
            events++;
            if (FAILED(IAudioRenderClient_GetBuffer(render, frames, &data))) { bad++; continue; }
            for (i = 0; i < frames; i++)
            {
                short v = (short)(16000 * sin(phase));
                phase += 2 * 3.14159265 * 1000 / 48000;
                ((short *)data)[2 * i] = ((short *)data)[2 * i + 1] = v;
            }
            IAudioRenderClient_ReleaseBuffer(render, frames, 0);
        }
        n = (UINT32)(2500 * 10000 / def_period);
        say("events", events > n / 2 && !misses && !bad, "%d events in 2.5 s (period %lld: ~%u), %d timeouts, %d GetBuffer(whole buffer) failures",
            events, def_period, n, misses, bad);
    }
    else say("events", 0, "no stream");

    /* the sound server's stream: the program's own format, marked exclusive; it sounds */
    DeleteFileA("C:\\spec.txt");
    unix_script("spec.sh", TRUE);
    txt = read_file("C:\\spec.txt", 5000);
    say("server_stream", txt && strstr(txt, "s16le 2ch 48000Hz") && strstr(txt, "wine.audioclient.exclusive = \"1\""),
        "server: %s", txt ? txt : "(none)");
    free(txt);
    {
        char *raw;
        HANDLE h;
        DWORD size = 0, t1 = GetTickCount();
        double sum = 0;
        while (GetTickCount() - t1 < 4000 && GetFileAttributesA("C:\\rec.done") == INVALID_FILE_ATTRIBUTES) Sleep(50);
        h = CreateFileA("C:\\rec.raw", GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL);
        if (h != INVALID_HANDLE_VALUE)
        {
            size = GetFileSize(h, NULL);
            raw = malloc(size + 2);
            ReadFile(h, raw, size, &size, NULL);
            CloseHandle(h);
            for (i = 0; i < size / 2; i++) sum += (double)((short *)raw)[i] * ((short *)raw)[i];
            free(raw);
        }
        sum = size ? sqrt(sum / (size / 2)) / 32768 : 0;
        say("sounds", sum > 0.1, "the output's monitor: rms %.3f over %lu bytes", sum, size);
    }

    /* --- the device is in use: exclusive and shared, here and in another process ------------ */
    ac2 = client(dev);
    hr = IAudioClient_Initialize(ac2, AUDCLNT_SHAREMODE_EXCLUSIVE, 0, def_period * 10, def_period, &f16.Format, NULL);
    say("in_use_excl", hr == AUDCLNT_E_DEVICE_IN_USE, "a second exclusive stream: %#lx", hr);
    IAudioClient_Release(ac2);
    hr = shared_init(dev, NULL);
    say("in_use_shared", hr == AUDCLNT_E_DEVICE_IN_USE, "a shared stream: %#lx", hr);
    DeleteFileA("C:\\child.txt");
    child = run("C:\\windows\\system32\\cmd.exe /c C:\\exclusive-probe.exe shared > C:\\child.txt");
    if (child) { WaitForSingleObject(child, 30000); CloseHandle(child); }
    txt = read_file("C:\\child.txt", 2000);
    sprintf(line, "hr=0x%08lx", (unsigned long)AUDCLNT_E_DEVICE_IN_USE);
    say("in_use_process", txt && strstr(txt, line), "another program's shared stream: %s", txt ? txt : "(none)");
    free(txt);
    /* another output is free */
    if (SUCCEEDED(IMMDeviceEnumerator_EnumAudioEndpoints(mmde, eRender, DEVICE_STATE_ACTIVE, &coll)))
    {
        UINT count = 0;
        WCHAR *id_def = NULL, *id;
        IMMDevice_GetId(dev, &id_def);
        IMMDeviceCollection_GetCount(coll, &count);
        for (i = 0; i < count && !dev2; i++)
        {
            IMMDevice *d;
            IMMDeviceCollection_Item(coll, i, &d);
            IMMDevice_GetId(d, &id);
            if (lstrcmpW(id, id_def)) dev2 = d; else IMMDevice_Release(d);
            CoTaskMemFree(id);
        }
    }
    hr = dev2 ? shared_init(dev2, &sh) : E_FAIL;
    say("other_free", hr == S_OK, "a shared stream on another output: %#lx", hr);
    if (sh) IAudioClient_Release(sh);

    /* --- released: the device is everyone's again ------------------------------------------ */
    IAudioClient_Stop(ac);
    if (render) IAudioRenderClient_Release(render);
    IAudioClient_Release(ac);
    Sleep(300);
    hr = shared_init(dev, NULL);
    say("released", hr == S_OK, "shared after the exclusive stream is gone: %#lx", hr);

    /* timer driven exclusive (a buffer of several periods) */
    ac = client(dev);
    hr = IAudioClient_Initialize(ac, AUDCLNT_SHAREMODE_EXCLUSIVE, 0, def_period * 10, def_period, &ffloat.Format, NULL);
    say("init_timer", hr == S_OK, "Initialize exclusive, timer driven, float: %#lx", hr);
    IAudioClient_Release(ac);
    (void)code;

    fflush(stdout);
    TerminateProcess(GetCurrentProcess(), 0);
    return 0;
}
