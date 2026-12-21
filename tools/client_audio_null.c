#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdio.h>
#include <unistd.h>

/* Keep FMOD's event system functional while selecting its device-free mixer.
 * This library is loaded only by the disposable QA client. */
typedef int (*event_init_fn)(void *, int, unsigned int, void *, unsigned int);
typedef int (*get_system_fn)(void *, void **);
typedef int (*set_output_fn)(void *, int);

static void fail(void)
{
    fputs("QA_NULL_AUDIO_ERROR: cannot select FMOD null output\n", stderr);
    _exit(120);
}

int null_output(void *, int) __asm__("_ZN4FMOD6System9setOutputE15FMOD_OUTPUTTYPE");
int null_output(void *system, int output)
{
    (void)output;
    set_output_fn next = (set_output_fn)dlsym(RTLD_NEXT,
        "_ZN4FMOD6System9setOutputE15FMOD_OUTPUTTYPE");
    if (!next) fail();
    return next(system, 2); /* FMOD_OUTPUTTYPE_NOSOUND; no OS audio device. */
}

int null_init(void *, int, unsigned int, void *, unsigned int)
    __asm__("_ZN4FMOD11EventSystem4initEijPvj");
int null_init(void *events, int channels, unsigned int flags, void *extra,
              unsigned int event_flags)
{
    event_init_fn next = (event_init_fn)dlsym(RTLD_NEXT, "_ZN4FMOD11EventSystem4initEijPvj");
    get_system_fn get_system = (get_system_fn)dlsym(RTLD_NEXT,
        "_ZN4FMOD11EventSystem15getSystemObjectEPPNS_6SystemE");
    void *system = NULL;
    if (!next || !get_system || get_system(events, &system) || !system || null_output(system, 2)) fail();
    int result = next(events, channels, flags, extra, event_flags);
    if (result) fail();
    fputs("QA_NULL_AUDIO: FMOD device-free mixer active\n", stderr);
    return result;
}
