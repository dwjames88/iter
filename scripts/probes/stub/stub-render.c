/* A stand-in for the render copy, for scripts/probes/stub-render-selftest.sh ONLY: it prints the lines a render copy prints (the launch timer's,
 * the smoke run's, the new shell's clean-exit line) as its mode file says, so the scripts' verdicts can be seen on every case without
 * launching the app. It touches nothing but stdout and, in one mode, a file in a folder the probe made. Built by the probe, never shipped.
 * Mode file: <bundle>/Contents/Resources/mode, line 1 the mode, line 2 a folder for the late crash report.
 *   clean      ready, stays up the -IterSmokeQuitAfter seconds, prints the exit line, exits 0
 *   noexit     the same without the exit line
 *   timeout    its content-ready line says " timeout=1" (the new shell's form), the rest as clean
 *   timeout25  its content-ready line says " timeout=25s" (the old shells' form)
 *   early      ready, then gone after one second, long before the quit time
 *   latecrash  as noexit, and 1.5 s after it exits a crash report appears in the folder of line 2
 *   nolines    prints no window-appeared or content-ready line (bench-launch)
 * Built with -DWITH_MARKER the binary holds the text of the exit line; without it the line is made at run time and the text is not in the file. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <time.h>
#include <libgen.h>

#ifdef WITH_MARKER
const char *iter_stub_marker = "smoke: exit clean";
#else
const char *iter_stub_marker = 0;
#endif
const char *iter_stub_timer_text = "first frame drawn";

int main(int argc, char **argv) {
    char exe[1024], mode[64] = "clean", folder[900] = "";
    strncpy(exe, argv[0], sizeof exe - 1); exe[sizeof exe - 1] = 0;
    char resources[1100]; snprintf(resources, sizeof resources, "%s/../Resources/mode", dirname(exe));
    FILE *f = fopen(resources, "r");
    if (f) { if (fgets(mode, sizeof mode, f)) mode[strcspn(mode, "\n")] = 0; if (fgets(folder, sizeof folder, f)) folder[strcspn(folder, "\n")] = 0; fclose(f); }
    int quit_after = 8;
    for (int i = 1; i + 1 < argc; i++) if (!strcmp(argv[i], "-IterSmokeQuitAfter")) quit_after = atoi(argv[i + 1]);
    setvbuf(stdout, NULL, _IOLBF, 0);
    long t = (long)time(NULL);
    if (strcmp(mode, "nolines")) {
        printf("iter-launch: window-appeared ms=100 t=%ld.000\n", t);
        printf("iter-launch: first-frame ms=120 t=%ld.000\n", t);
        const char *tail = !strcmp(mode, "timeout") ? " timeout=1" : !strcmp(mode, "timeout25") ? " timeout=25s" : "";
        printf("iter-launch: content-ready ms=140 t=%ld.000 panel=trip trips=1 results=0%s\n", t, tail);
    } else printf("iter-launch: first-frame ms=120 t=%ld.000\n", t);
    printf("smoke: ready trips=1 stops=2 route=trip\n");
    if (!strcmp(mode, "early")) { sleep(1); return 0; }
    sleep(quit_after);
    if (!strcmp(mode, "clean") || !strcmp(mode, "timeout") || !strcmp(mode, "timeout25")) {
        if (iter_stub_marker) puts(iter_stub_marker); else printf("smoke: exit %s\n", "clean");
    }
    if (!strcmp(mode, "latecrash") && folder[0]) {
        if (fork() == 0) {
            setsid(); sleep(2);
            char report[1100]; snprintf(report, sizeof report, "%s/Iter-stub-%d.ips", folder, (int)getpid());
            FILE *r = fopen(report, "w"); if (r) { fputs("{\"stub\":true}\n", r); fclose(r); }
            _exit(0);
        }
    }
    (void)iter_stub_timer_text;
    return 0;
}
