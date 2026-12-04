/* leantea_files.c — files readable by their owner only (mode 0600) from the
 * moment they exist, for LeanTea.Os.PrivateFile.
 *
 * Lean's `IO.FS.Handle.mk` creates a file with mode 0666 & ~umask and
 * follows a symlink at the path. Setting the mode afterwards
 * (`IO.setAccessRights`) leaves a window in which another user who can
 * reach the directory opens the file and keeps the descriptor. Here the
 * mode is given to open(2), and the file is checked through the
 * descriptor before anything is written:
 *
 *   - a symlink at the path is refused (O_NOFOLLOW);
 *   - a FIFO does not block the open (O_NONBLOCK) and, like anything but a
 *     regular file, is refused;
 *   - a file with more than one link is refused: a hard link to another
 *     file of ours, which truncating would clobber;
 *   - a file another user owns is refused;
 *   - an existing file is set to 0600 (fchmod) before it is written.
 *
 * Surface:
 *   writePrivate : String -> ByteArray -> UInt8 (how) -> IO Unit
 *     how 0: a new file only (O_EXCL; fails if anything is there)
 *     how 1: a new file, or one this user owns, truncated
 *     how 2: appended to a file this user owns (created if missing)
 *
 * Errors come back as IO user errors: "<what> <path>: <strerror>". */

#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>

#include <lean/lean.h>

#ifndef O_CLOEXEC
#define O_CLOEXEC 0
#endif

static lean_obj_res path_err(const char *what, const char *path, int e) {
    char buf[1024];
    snprintf(buf, sizeof(buf), "%s %s: %s", what, path, strerror(e));
    return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string(buf)));
}

/* A descriptor open for writing with mode 0600, or -errno. */
static int open_private(const char *path, uint8_t how) {
    int flags = O_WRONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK;
    if (how == 0) flags |= O_CREAT | O_EXCL;
    else if (how == 1) flags |= O_CREAT;
    else flags |= O_CREAT | O_APPEND;
    int fd = open(path, flags, 0600);
    if (fd < 0) return -errno;
    struct stat st;
    int e = 0;
    if (fstat(fd, &st) != 0) e = errno;
    else if (!S_ISREG(st.st_mode) || st.st_nlink != 1) e = EINVAL;
    else if (st.st_uid != geteuid()) e = EPERM;
    else if (fchmod(fd, 0600) != 0) e = errno;
    else if (how == 1 && ftruncate(fd, 0) != 0) e = errno;
    if (e != 0) { close(fd); return -e; }
    return fd;
}

/* All of `bytes` to `fd`, then close it: 0 or an errno. */
static int write_all_close(int fd, b_lean_obj_arg bytes) {
    const uint8_t *b = lean_sarray_cptr(bytes);
    size_t len = lean_sarray_size(bytes), done = 0;
    while (done < len) {
        ssize_t n = write(fd, b + done, len - done);
        if (n < 0) {
            if (errno == EINTR) continue;
            int e = errno;
            close(fd);
            return e;
        }
        done += (size_t)n;
    }
    return close(fd) != 0 ? errno : 0;
}

LEAN_EXPORT lean_obj_res leantea_file_write_private(b_lean_obj_arg path_obj, b_lean_obj_arg bytes,
                                                    uint8_t how, lean_object *w) {
    (void)w;
    const char *path = lean_string_cstr(path_obj);
    if (how > 2) return path_err("open", path, EINVAL);
    int fd = open_private(path, how);
    if (fd < 0) return path_err("open", path, -fd);
    int e = write_all_close(fd, bytes);
    if (e != 0) return path_err("write", path, e);
    return lean_io_result_mk_ok(lean_box(0));
}
