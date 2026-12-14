/* mtactx-probe: COM's contexts as C#/WinRT relies on them (test/mtactx-gate.sh, GitHub #38).
 * Prints "mta_same=0|1" (two MTA threads have one context token), "sta_other=0|1" (an STA thread
 * has its own), "implicit_same=0|1" (a thread without CoInitialize, in the implicit MTA, the MTA's)
 * and "inside=0|1" (in IContextCallback::ContextCallback of the first MTA thread's context, called
 * from the second MTA thread, the current token is that context's).
 * SPDX-License-Identifier: LGPL-2.1-or-later */
#define COBJMACROS
#include <windows.h>
#include <objbase.h>
#include <ctxtcall.h>
#include <stdio.h>

static ULONG_PTR tok_a, tok_b, tok_sta, tok_imp, tok_in;
static IContextCallback *ctx_a;
static HANDLE ev_a;

static HRESULT CALLBACK in_ctx(ComCallData *data)
{
    (void)data;
    CoGetContextToken(&tok_in);
    return S_OK;
}

static DWORD WINAPI thread_a(void *arg)
{
    (void)arg;
    CoInitializeEx(NULL, COINIT_MULTITHREADED);
    CoGetContextToken(&tok_a);
    CoGetObjectContext(&IID_IContextCallback, (void **)&ctx_a);
    SetEvent(ev_a);
    Sleep(4000);
    CoUninitialize();
    return 0;
}

static DWORD WINAPI thread_b(void *arg)
{
    ComCallData data = {0};
    (void)arg;
    CoInitializeEx(NULL, COINIT_MULTITHREADED);
    CoGetContextToken(&tok_b);
    if (ctx_a) IContextCallback_ContextCallback(ctx_a, in_ctx, &data, &IID_IUnknown, 2, NULL);
    CoUninitialize();
    return 0;
}

static DWORD WINAPI thread_sta(void *arg)
{
    (void)arg;
    CoInitializeEx(NULL, COINIT_APARTMENTTHREADED);
    CoGetContextToken(&tok_sta);
    CoUninitialize();
    return 0;
}

static DWORD WINAPI thread_imp(void *arg)
{
    (void)arg;
    CoGetContextToken(&tok_imp);   /* no CoInitialize: the implicit MTA (the process has one) */
    return 0;
}

int main(void)
{
    HANDLE h;
    ev_a = CreateEventW(NULL, TRUE, FALSE, NULL);
    CreateThread(NULL, 0, thread_a, NULL, 0, NULL);
    WaitForSingleObject(ev_a, 5000);
    h = CreateThread(NULL, 0, thread_b, NULL, 0, NULL); WaitForSingleObject(h, 5000);
    h = CreateThread(NULL, 0, thread_sta, NULL, 0, NULL); WaitForSingleObject(h, 5000);
    h = CreateThread(NULL, 0, thread_imp, NULL, 0, NULL); WaitForSingleObject(h, 5000);
    printf("mta_same=%d sta_other=%d implicit_same=%d inside=%d\n", tok_a && tok_a == tok_b,
           tok_sta && tok_sta != tok_a, tok_imp && tok_imp == tok_a, tok_in && tok_in == tok_a);
    fflush(stdout);
    return 0;
}
