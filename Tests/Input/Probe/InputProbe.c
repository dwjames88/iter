// InputProbe.c: the real-input rig's measuring probe (TESTING-INPUT.md, "Performance"). A tiny dylib that `scripts/test-input-ios.sh perf`
// builds for the iOS Simulator and the perf test injects into the app UNDER TEST ONLY, through DYLD_INSERT_LIBRARIES in that app's launch
// environment. It changes nothing in the app and does nothing unless its environment variables are set:
//
//   ITER_CONSOLE_LOG=<file>        the app's standard output and error are redirected to this file (line buffered): "the app's console, kept".
//   ITER_STALL_LOG=<file>          a watchdog thread asks the main queue for an answer every 25 ms. When the answer is more than the
//                                  threshold late, it writes "stall-start", then samples the main thread's stack (suspend it, read pc, lr and
//                                  the frame-pointer chain, resume: no allocation while it is stopped) every 50 ms into memory, and when the main
//                                  queue has answered it writes the samples (dladdr is not called during a stall: it takes dyld's lock, which the
//                                  main thread holds while it loads an image, and that made the first version's samples sparse in exactly the
//                                  dyld stalls) and "stall-end ms=...".
//                                  The "probe-loaded" line carries t0-unix (the wall clock at probe load, seconds) and since-exec-ms (how long
//                                  after the kernel started the process the probe loaded), so a stall's at-ms plus since-exec-ms is "ms since
//                                  process start", the clock of the app's own `iter-launch:` lines.
//   ITER_STALL_THRESHOLD_MS=<n>    default 250.
//   ITER_PROBE_START_MS=<n>        the watchdog starts this long after the probe loads (default 500; 0 watches the launch itself: the main queue cannot
//                                  answer before the run loop starts, so the whole pre-run-loop launch is one "stall" sampled every 50 ms).
//
// Stack addresses are written with dladdr's image and symbol (Swift names mangled; the analysers demangle them). A frame in an image that has no
// symbol for it (a Release build of the app is stripped of local symbols) is written as `#n addr image base=0xBASE`, which is what `atos -l` needs
// with the Release dSYM (Tests/Input/Tools/symbolicate_stalls.py). A stall the
// UI test itself causes (an accessibility snapshot) shows in the stack as XCTest or AX frames: read the frames before blaming the app.
// Not built for any Mac target and never loaded into the real app.
#include <dispatch/dispatch.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <mach/mach.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysctl.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>

static mach_port_t g_main_thread;
static int g_log_fd = -1;
static uint64_t g_threshold_ns = 250ull * 1000000ull;
static uint64_t g_t0;
static useconds_t g_start_delay_us = 500000;   // ITER_PROBE_START_MS: when the watchdog starts looking (default 500 ms after the probe loads)
static _Atomic uint64_t g_ping_sent;     // uptime ns of the outstanding ping, 0 when none
static _Atomic uint64_t g_stall_ns;      // length of the last finished stall (reported by the main queue's answer)

static uint64_t now_ns(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW); }

static void logf_(const char *fmt, ...) {
    if (g_log_fd < 0) return;
    char buf[1024];
    va_list ap; va_start(ap, fmt);
    int n = vsnprintf(buf, sizeof buf, fmt, ap);
    va_end(ap);
    if (n > 0) { if (n > (int)sizeof buf - 1) n = (int)sizeof buf - 1; (void)!write(g_log_fd, buf, (size_t)n); }
}

#define MAX_FRAMES 768   // SwiftUI stacks are deep: at 96 frames 45% of the samples lost their outermost frames (the app's own view bodies); 768 keeps them whole
#define MAX_SAMPLES 80

static uintptr_t g_pcs[MAX_SAMPLES][MAX_FRAMES];   // one stall's samples, kept in memory until the stall is over
static int g_nframes[MAX_SAMPLES];
static uint64_t g_sample_at[MAX_SAMPLES];

// Reads the main thread's stack while it is suspended. Nothing here allocates or takes a lock the main thread could hold.
static int capture_main_stack(uintptr_t *pcs, int max) {
    if (thread_suspend(g_main_thread) != KERN_SUCCESS) return 0;
    int n = 0;
    arm_thread_state64_t st;
    mach_msg_type_number_t cnt = ARM_THREAD_STATE64_COUNT;
    if (thread_get_state(g_main_thread, ARM_THREAD_STATE64, (thread_state_t)&st, &cnt) == KERN_SUCCESS) {
        uintptr_t pc = (uintptr_t)arm_thread_state64_get_pc(st);
        uintptr_t lr = (uintptr_t)arm_thread_state64_get_lr(st);
        uintptr_t fp = (uintptr_t)arm_thread_state64_get_fp(st);
        pcs[n++] = pc;
        if (lr) pcs[n++] = lr;
        while (n < max && fp && (fp & 7) == 0) {
            uintptr_t frame[2];
            vm_size_t got = 0;
            if (vm_read_overwrite(mach_task_self(), (vm_address_t)fp, sizeof frame, (vm_address_t)frame, &got) != KERN_SUCCESS || got != sizeof frame) break;
            if (frame[1]) pcs[n++] = frame[1];
            if (frame[0] <= fp) break;
            fp = frame[0];
        }
    }
    thread_resume(g_main_thread);
    return n;
}

static void write_stack(const char *tag, uintptr_t *pcs, int n, uint64_t at_ns) {
    logf_("%s at-ms=%llu frames=%d\n", tag, (unsigned long long)((at_ns - g_t0) / 1000000ull), n);
    for (int i = 0; i < n; i++) {
        Dl_info info;
        if (dladdr((void *)pcs[i], &info) && info.dli_fname) {
            const char *slash = strrchr(info.dli_fname, '/');
            const char *image = slash ? slash + 1 : info.dli_fname;
            if (info.dli_sname) {
                logf_("  #%d %p %s %s + %lu\n", i, (void *)pcs[i], image, info.dli_sname, (unsigned long)((uintptr_t)pcs[i] - (uintptr_t)info.dli_saddr));
            } else {
                logf_("  #%d %p %s base=%p\n", i, (void *)pcs[i], image, info.dli_fbase);
            }
        } else {
            logf_("  #%d %p ?\n", i, (void *)pcs[i]);
        }
    }
}

static void *watchdog(void *arg) {
    (void)arg;
    usleep(g_start_delay_us);   // let the app finish launching (ITER_PROBE_START_MS=0 watches the launch itself)
    for (;;) {
        usleep(25000);
        uint64_t sent = atomic_load(&g_ping_sent);
        uint64_t t = now_ns();
        if (sent == 0) {
            atomic_store(&g_ping_sent, t);
            dispatch_async(dispatch_get_main_queue(), ^{
                uint64_t answered = now_ns();
                uint64_t was = atomic_exchange(&g_ping_sent, 0);
                if (was && answered - was > g_threshold_ns) {
                    atomic_store(&g_stall_ns, answered - was);
                    logf_("stall-end ms=%llu at-ms=%llu\n", (unsigned long long)((answered - was) / 1000000ull), (unsigned long long)((answered - g_t0) / 1000000ull));
                }
            });
            continue;
        }
        if (t - sent > g_threshold_ns) {
            logf_("stall-start waited-ms=%llu at-ms=%llu\n", (unsigned long long)((t - sent) / 1000000ull), (unsigned long long)((t - g_t0) / 1000000ull));
            int taken = 0;
            while (taken < MAX_SAMPLES) {
                g_nframes[taken] = capture_main_stack(g_pcs[taken], MAX_FRAMES);
                g_sample_at[taken] = now_ns();
                taken++;
                // Wait 50 ms, or until the main queue answers.
                for (int w = 0; w < 2; w++) { usleep(25000); if (atomic_load(&g_ping_sent) == 0) break; }
                if (atomic_load(&g_ping_sent) == 0) break;
            }
            // Wait for the answer before the next ping so a long stall is one stall.
            while (atomic_load(&g_ping_sent) != 0) usleep(10000);
            // The main thread is free again: only now is it safe to ask dyld about addresses.
            for (int i = 0; i < taken; i++) write_stack("sample", g_pcs[i], g_nframes[i], g_sample_at[i]);
        }
    }
    return NULL;
}

__attribute__((constructor))
static void probe_init(void) {
    const char *console = getenv("ITER_CONSOLE_LOG");
    const char *stalls = getenv("ITER_STALL_LOG");
    if (!console && !stalls) return;
    g_t0 = now_ns();
    g_main_thread = mach_thread_self();   // constructors run on the main thread at launch
    if (console) {
        int fd = open(console, O_WRONLY | O_CREAT | O_APPEND, 0644);
        if (fd >= 0) { dup2(fd, 1); dup2(fd, 2); close(fd); setvbuf(stdout, NULL, _IOLBF, 0); setvbuf(stderr, NULL, _IOLBF, 0); }
    }
    if (stalls) {
        g_log_fd = open(stalls, O_WRONLY | O_CREAT | O_APPEND, 0644);
        const char *sd = getenv("ITER_PROBE_START_MS");
        if (sd && *sd >= '0' && *sd <= '9') g_start_delay_us = (useconds_t)atoi(sd) * 1000u;
        const char *th = getenv("ITER_STALL_THRESHOLD_MS");
        if (th && atoi(th) > 0) g_threshold_ns = (uint64_t)atoi(th) * 1000000ull;
        struct timeval wall; gettimeofday(&wall, NULL);
        long long since_exec_ms = -1;
        int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_PID, (int)getpid()};
        struct kinfo_proc kp; size_t kplen = sizeof kp;
        if (sysctl(mib, 4, &kp, &kplen, NULL, 0) == 0) {
            struct timeval st = kp.kp_proc.p_starttime;
            since_exec_ms = ((long long)wall.tv_sec - (long long)st.tv_sec) * 1000ll + ((long long)wall.tv_usec - (long long)st.tv_usec) / 1000ll;
        }
        logf_("probe-loaded pid=%d threshold-ms=%llu t0-unix=%lld.%03d since-exec-ms=%lld\n", (int)getpid(), (unsigned long long)(g_threshold_ns / 1000000ull),
              (long long)wall.tv_sec, (int)(wall.tv_usec / 1000), since_exec_ms);
        pthread_t t;
        pthread_attr_t attr;
        pthread_attr_init(&attr);
        pthread_attr_setdetachstate(&attr, PTHREAD_CREATE_DETACHED);
        pthread_create(&t, &attr, watchdog, NULL);
    }
}
