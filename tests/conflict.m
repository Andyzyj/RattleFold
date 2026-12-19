#include <assert.h>
#include <errno.h>
#include <libproc.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

extern int tray_conflict(void);
extern int tray_foreign(void);

static pid_t candidate;
static const char *candidate_path;
static int listing_error;
static int path_error;

int proc_listpids(uint32_t type, uint32_t typeinfo, void *buffer, int buffersize) {
    assert(type == PROC_UID_ONLY);
    assert(typeinfo == geteuid());
    if (listing_error) {
        errno = listing_error;
        return -1;
    }
    pid_t processes[] = {getpid(), candidate};
    if (buffer != NULL) {
        assert((size_t)buffersize >= sizeof(processes));
        memcpy(buffer, processes, sizeof(processes));
    }
    return sizeof(processes);
}

int proc_pidpath(int pid, void *buffer, uint32_t buffersize) {
    assert(pid == candidate);
    if (path_error) {
        errno = path_error;
        return 0;
    }
    size_t length = strlen(candidate_path);
    assert(length < buffersize);
    memcpy(buffer, candidate_path, length + 1);
    return (int)length;
}

static void expect(const char *label, int expected) {
    int actual = tray_conflict();
    if (actual != expected) {
        fprintf(stderr, "%s: expected %d, got %d\n", label, expected, actual);
        exit(EXIT_FAILURE);
    }
}

int main(void) {
    candidate = getpid() + 1;
    const char *const matches[] = {
        "/somewhere/menubar-linked",
        "/somewhere/RattleTray",
        "/somewhere/RattleFold",
        "/somewhere/RattleMenuBar",
        "/somewhere/rAtTlEmEnUbAr.APP/Contents/MacOS/Tray",
        "/somewhere/Rattle Menu Bar/Contents/MacOS/RattleMenuBar",
        "/somewhere/RattleMenuBar-Preview-Debug.app/Contents/MacOS/Tray",
        "/somewhere/Rattle-Menu-Bar_v1.2-PREVIEW",
    };
    const char *const nonmatches[] = {
        "/Applications/Example.app/Contents/MacOS/Example",
        "/usr/local/bin/rattle",
        "/somewhere/build-RattleMenuBar",
        "/somewhere/RattleMenuBar-release-build",
        "/somewhere/RattleMenuBar.sh",
        "/somewhere/RattleMenuBar-release.sh",
        "/somewhere/RattleMenuBarTests",
        "/somewhere/RattleMenuBar-observer",
        "/somewhere/RattleTrayObserver",
        "/somewhere/RattleMenuBar-",
        "/somewhere/RattleMenuBar_",
        "/somewhere/RattleMenuBar.app/Contents/Resources/Contents/MacOS/Tray",
        "/somewhere/RattleMenuBar/Contents/MacOS/Tray",
    };
    for (size_t i = 0; i < sizeof(matches) / sizeof(*matches); ++i) {
        candidate_path = matches[i];
        expect(candidate_path, candidate);
    }
    for (size_t i = 0; i < sizeof(nonmatches) / sizeof(*nonmatches); ++i) {
        candidate_path = nonmatches[i];
        expect(candidate_path, 0);
    }

    candidate_path = "/somewhere/RattleFold.app/Contents/MacOS/RattleFold";
    assert(tray_foreign() == 0);
    candidate_path = "/somewhere/RattleTray.app/Contents/MacOS/RattleTray";
    assert(tray_foreign() == candidate);
    path_error = ESRCH;
    expect("Process exited during scan", 0);
    path_error = EPERM;
    expect("One executable path cannot be read", 0);
    path_error = EIO;
    expect("Executable query failed", -1);
    listing_error = EIO;
    expect("Process listing failed", -1);
    puts("Conflict checks passed.");
}
