#import <Foundation/Foundation.h>

#include <dispatch/dispatch.h>
#include <errno.h>
#include <libproc.h>
#include <limits.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static bool matches_executable(const char *path) {
    if (strcasestr(path, "rattle") == NULL && strcasestr(path, "menubar-linked") == NULL) {
        return false;
    }

    @autoreleasepool {
        static NSRegularExpression *pattern;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            pattern = [NSRegularExpression
                regularExpressionWithPattern:
                    @"(?:^|/)(?:menubar-linked|rattletray|rattlefold|rattle[ _-]?menu[ _-]?bar"
                    @"(?:[ _-](?:alpha|beta|debug|dev|linked|preview|prototype|release|v?[0-9]+(?:\\.[0-9]+)*))*)"
                    @"(?:\\.app(?:/Contents/MacOS/[^/]+)?)?\\z"
                options:NSRegularExpressionCaseInsensitive
                error:NULL];
        });
        NSString *image = [NSString stringWithUTF8String:path];
        return image != nil &&
               [pattern firstMatchInString:image options:0 range:NSMakeRange(0, image.length)] != nil;
    }
}

static int scan(bool include_self_name) {
    uid_t uid = geteuid();
    int capacity = proc_listpids(PROC_UID_ONLY, uid, NULL, 0);
    if (capacity <= 0 || capacity > INT_MAX / 2) {
        return -1;
    }

    pid_t *pids = NULL;
    int bytes;
    do {
        capacity *= 2;
        pid_t *buffer = realloc(pids, (size_t)capacity);
        if (buffer == NULL) {
            free(pids);
            return -1;
        }
        pids = buffer;
        bytes = proc_listpids(PROC_UID_ONLY, uid, pids, capacity);
    } while (bytes == capacity && capacity <= INT_MAX / 2);

    int result = -1;
    if (bytes > 0 && bytes < capacity && bytes % (int)sizeof(*pids) == 0) {
        pid_t self = getpid();
        result = 0;
        for (int i = 0; i < bytes / (int)sizeof(*pids); ++i) {
            pid_t pid = pids[i];
            if (pid <= 0 || pid == self) {
                continue;
            }
            char path[PROC_PIDPATHINFO_MAXSIZE];
            errno = 0;
            int length = proc_pidpath(pid, path, sizeof(path));
            if (length <= 0) {
                if (errno != ESRCH && errno != ENOENT && errno != EACCES && errno != EPERM) {
                    result = -1;
                }
                continue;
            }
            if ((size_t)length >= sizeof(path)) {
                result = -1;
                continue;
            }
            path[length] = '\0';
            const char *leaf = strrchr(path, '/');
            if (!include_self_name && !strcasecmp(leaf ? leaf + 1 : path, "RattleFold")) continue;
            if (matches_executable(path)) {
                result = pid;
                break;
            }
        }
    }

    free(pids);
    return result;
}

int tray_conflict(void) { return scan(true); }

// A short-lived --check or --inspect invocation must not shut down the running instance.
int tray_foreign(void) { return scan(false); }
