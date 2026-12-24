// InputProbe.c: the real-input rig's measuring probe (TESTING-INPUT.md, "Performance"). A tiny dylib that `scripts/test-input-ios.sh perf`
// builds for the iOS Simulator and the perf test injects into the app UNDER TEST ONLY, through DYLD_INSERT_LIBRARIES in that app's launch
// environment. It changes nothing in the app and does nothing unless its environment variables are set:
//
//   ITER_CONSOLE_LOG=<file>        the app's standard output and error are redirected to this file (line buffered): "the app's console, kept".
//   ITER_STALL_LOG=<file>          a watchdog thread asks the main queue for an answer every 25 ms. When the answer is more than the
//                                  threshold late, it writes "stall-start", then samples the main thread's stack (suspend it, read pc, lr and
//                                  the frame-pointer chain, resume: no allocation while it is stopped) every 100 ms, then "stall-end ms=...".
//   ITER_STALL_THRESHOLD_MS=<n>    default 250.
//
// Stack addresses are written with dladdr's image and symbol (Swift names mangled; scripts/test-input-ios.sh demangles them). A stall the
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
#include <time.h>
#include <unistd.h>

static mach_port_t g_main_thread;
static int g_log_fd = -1;
static uint64_t g_threshold_ns = 250ull * 1000000ull;
static uint64_t g_t0;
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

#define MAX_FRAMES 48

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

static void write_stack(const char *tag, uintptr_t *pcs, int n) {
    logf_("%s at-ms=%llu frames=%d\n", tag, (unsigned long long)((now_ns() - g_t0) / 1000000ull), n);
    for (int i = 0; i < n; i++) {
        Dl_info info;
        if (dladdr((void *)pcs[i], &info) && info.dli_sname) {
            const char *image = info.dli_fname ? strrchr(info.dli_fname, '/') : NULL;
            logf_("  #%d %p %s %s + %lu\n", i, (void *)pcs[i], image ? image + 1 : "?", info.dli_sname, (unsigned long)((uintptr_t)pcs[i] - (uintptr_t)info.dli_saddr));
        } else {
            logf_("  #%d %p ?\n", i, (void *)pcs[i]);
        }
    }
}

static void *watchdog(void *arg) {
    (void)arg;
    usleep(500000);   // let the app finish launching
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
            for (int s = 0; s < 12; s++) {
                uintptr_t pcs[MAX_FRAMES];
                int n = capture_main_stack(pcs, MAX_FRAMES);
                write_stack("sample", pcs, n);
                // Wait 100 ms, or until the main queue answers.
                for (int w = 0; w < 4; w++) { usleep(25000); if (atomic_load(&g_ping_sent) == 0) break; }
                if (atomic_load(&g_ping_sent) == 0) break;
            }
            // Wait for the answer before the next ping so a long stall is one stall.
            while (atomic_load(&g_ping_sent) != 0) usleep(10000);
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
        const char *th = getenv("ITER_STALL_THRESHOLD_MS");
        if (th && atoi(th) > 0) g_threshold_ns = (uint64_t)atoi(th) * 1000000ull;
        logf_("probe-loaded pid=%d threshold-ms=%llu\n", (int)getpid(), (unsigned long long)(g_threshold_ns / 1000000ull));
        pthread_t t;
        pthread_attr_t attr;
        pthread_attr_init(&attr);
        pthread_attr_setdetachstate(&attr, PTHREAD_CREATE_DETACHED);
        pthread_create(&t, &attr, watchdog, NULL);
    }
}
