#include <dispatch/dispatch.h>
#include <limits.h>
#include <signal.h>
#include <stdlib.h>
#include <unistd.h>

static pid_t launcher;
static dispatch_source_t launcher_exit;

static void stop_game(void *unused) {
    _exit(128 + SIGTERM);
}

static void check_parent(void *unused) {
    if (getppid() != launcher) stop_game(NULL);
}

/* An exported game can also run directly. Arm the watch only for launches
   owned by GameMain. Registration is asynchronous, so check both sides of it. */
__attribute__((constructor))
static void watch_launcher(void) {
    const char *value = getenv("PS3TOAPPLE_LAUNCHER_PID");
    if (!value || !*value) return;
    char *end;
    long number = strtol(value, &end, 10);
    if (*end || number <= 1 || number > INT_MAX) return;
    launcher = (pid_t)number;
    check_parent(NULL);
    launcher_exit = dispatch_source_create(DISPATCH_SOURCE_TYPE_PROC, launcher,
        DISPATCH_PROC_EXIT, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0));
    if (!launcher_exit) return;
    dispatch_source_set_event_handler_f(launcher_exit, stop_game);
    dispatch_source_set_registration_handler_f(launcher_exit, check_parent);
    dispatch_resume(launcher_exit);
}
