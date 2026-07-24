#define _GNU_SOURCE

#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>

static void warn_errno(const char *operation, const char *path) {
    fprintf(stderr, "exedev-init: %s %s: %s\n", operation, path, strerror(errno));
}

static void ensure_directory(const char *path, mode_t mode) {
    if (mkdir(path, mode) == -1 && errno != EEXIST) {
        warn_errno("mkdir", path);
    }
}

static void write_setting(const char *path, const char *value) {
    int fd = open(path, O_WRONLY | O_CLOEXEC);
    if (fd == -1) {
        if (errno != ENOENT && errno != EACCES && errno != EROFS) {
            warn_errno("open", path);
        }
        return;
    }

    size_t remaining = strlen(value);
    const char *cursor = value;
    while (remaining > 0) {
        ssize_t written = write(fd, cursor, remaining);
        if (written == -1) {
            warn_errno("write", path);
            break;
        }
        cursor += written;
        remaining -= (size_t)written;
    }

    if (close(fd) == -1) {
        warn_errno("close", path);
    }
}

static void prepare_runtime_mounts(void) {
    /* The NixOS rootfs tarball does not contain /run. Create the parent first
       so NixOS can mark the exe.dev guest as a container before systemd starts. */
    ensure_directory("/run", 0755);
    ensure_directory("/run/systemd", 0755);
    ensure_directory("/sys/fs/cgroup", 0755);

    if (access("/sys/fs/cgroup/cgroup.controllers", F_OK) == -1) {
        if (mount("none", "/sys/fs/cgroup", "cgroup2", 0, NULL) == -1 && errno != EBUSY) {
            warn_errno("mount cgroup2 on", "/sys/fs/cgroup");
        }
    }

    /* Kata-style runtimes may present /proc/sys as a read-only bind mount. */
    if (mount(NULL, "/proc/sys", NULL, MS_REMOUNT | MS_BIND, NULL) == -1) {
        if (mount("proc", "/proc/sys", "proc", MS_REMOUNT, NULL) == -1) {
            warn_errno("remount", "/proc/sys");
        }
    }

    write_setting("/proc/sys/net/ipv4/ip_unprivileged_port_start", "0\n");
    write_setting("/proc/sys/net/ipv6/ip_unprivileged_port_start", "0\n");
}

int main(void) {
    static const char *const candidates[] = {
        "/nix/var/nix/profiles/system/init",
        "/init",
        "/sbin/init",
        NULL,
    };

    if (getpid() != 1) {
        fprintf(stderr, "exedev-init: must run as PID 1\n");
        return 1;
    }

    prepare_runtime_mounts();

    for (size_t index = 0; candidates[index] != NULL; ++index) {
        const char *path = candidates[index];
        if (access(path, X_OK) == -1) {
            continue;
        }

        char *argv[] = {
            (char *)path,
            (char *)"--show-status=true",
            NULL,
        };

        fprintf(stderr, "exedev-init: starting %s\n", path);
        execv(path, argv);
        warn_errno("exec", path);
    }

    fprintf(stderr, "exedev-init: no usable NixOS init found\n");
    return 127;
}
