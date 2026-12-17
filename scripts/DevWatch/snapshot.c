#include <dirent.h>
#include <poll.h>
#include <sys/stat.h>

// Notifications are hints. The snapshot remains authoritative, including on
// overflow, atomic replacement, missing paths and descriptor exhaustion.
#ifdef __linux__
#include <sys/inotify.h>
static int changes_fd = -1;
static void subscribe_path(const char *path) {
  if (changes_fd < 0) changes_fd = inotify_init1(IN_NONBLOCK | IN_CLOEXEC);
  if (changes_fd >= 0)
    inotify_add_watch(changes_fd, path, IN_CLOSE_WRITE | IN_ATTRIB | IN_CREATE |
      IN_DELETE | IN_MOVED_FROM | IN_MOVED_TO | IN_MOVE_SELF | IN_DELETE_SELF);
}
#elif defined(__APPLE__)
#include <sys/event.h>
#include <sys/resource.h>
static int changes_fd = -1;
static int subscriptions[512];
static size_t subscribed;
static void subscribe_path(const char *path) {
  static size_t limit = sizeof(subscriptions) / sizeof(*subscriptions);
  if (changes_fd < 0) {
    struct rlimit fds;
    if (!getrlimit(RLIMIT_NOFILE, &fds) && fds.rlim_cur / 2 < limit) limit = fds.rlim_cur / 2;
    changes_fd = kqueue();
    if (changes_fd < 0) return;
    fcntl(changes_fd, F_SETFD, FD_CLOEXEC);
  }
  if (subscribed >= limit) return;
  int fd = open(path, O_EVTONLY | O_CLOEXEC);
  if (fd < 0) return;
  struct kevent event;
  EV_SET(&event, fd, EVFILT_VNODE, EV_ADD | EV_CLEAR,
    NOTE_WRITE | NOTE_DELETE | NOTE_RENAME | NOTE_ATTRIB | NOTE_REVOKE, 0, NULL);
  if (kevent(changes_fd, &event, 1, NULL, 0, NULL) == 0) subscriptions[subscribed++] = fd;
  else close(fd);
}
#else
static int changes_fd = -1;
static void subscribe_path(const char *path) {}
#endif

static bool watching, armed;
void bwf_wait_for_edit(void) {
  // Plain snapshot consumers (including NativeBuild) never need descriptors.
  if (!watching) {
    watching = true;
    armed = false;
    return;
  }
  struct pollfd fds[] = {{changes_fd, POLLIN, 0}, {STDIN_FILENO, POLLIN, 0}};
  if (poll(fds, 2, 50) > 0 && fds[0].revents) {
    // Rebuild subscriptions from the next traversal, dropping moved files.
    close(changes_fd);
    changes_fd = -1;
#ifdef __APPLE__
    while (subscribed) close(subscriptions[--subscribed]);
#endif
    armed = false;
  }
}

static Term bwf_stamp(Env e, const char *path, const struct stat *info, Term stamps) {
#ifdef __APPLE__
  struct timespec modified = info->st_mtimespec, changed = info->st_ctimespec;
#else
  struct timespec modified = info->st_mtim, changed = info->st_ctim;
#endif
  char identity[192];
  int len = snprintf(identity, sizeof(identity), "%ju/%ju/%jd/%jd/%ld/%jd/%ld",
    (uintmax_t)info->st_dev, (uintmax_t)info->st_ino, (intmax_t)info->st_size,
    (intmax_t)modified.tv_sec, modified.tv_nsec, (intmax_t)changed.tv_sec, changed.tv_nsec);
  Term item = io_node(e, CID(Stamp), io_str(e, path, strlen(path)), io_str(e, identity, (size_t)len));
  return io_node(e, CID(Con), item, stamps);
}

static Term bwf_walk(Env e, const char *path, Term stamps, bool recursive) {
  struct stat info;
  if (lstat(path, &info) != 0) return stamps;
  if (watching && !armed && (S_ISDIR(info.st_mode) || S_ISREG(info.st_mode))) subscribe_path(path);
  if (S_ISLNK(info.st_mode)) {
    return stat(path, &info) == 0 && S_ISREG(info.st_mode) ? bwf_stamp(e, path, &info, stamps) : stamps;
  }
  if (S_ISREG(info.st_mode)) return bwf_stamp(e, path, &info, stamps);
  if (!S_ISDIR(info.st_mode) || !recursive) return stamps;
  DIR *directory = opendir(path);
  if (!directory) return stamps;
  size_t length = strlen(path);
  bool descend = length < 12 || strcmp(path + length - 12, "/scripts/bun") != 0;
  struct dirent *entry;
  while ((entry = readdir(directory))) {
    if (!strcmp(entry->d_name, ".") || !strcmp(entry->d_name, "..") || !strcmp(entry->d_name, ".bwf") || !strcmp(entry->d_name, "Gen") || !strcmp(entry->d_name, "Gen.bend")) continue;
    char *child = NULL;
    if (asprintf(&child, "%s/%s", path, entry->d_name) < 0) continue;
    // The runtime watcher reports fixture changes separately from schema edits.
    if (strcmp(child + length, "/Fixtures.sql") || !getenv("BWF_FIXTURE_PATH"))
      stamps = bwf_walk(e, child, stamps, descend);
    free(child);
  }
  closedir(directory);
  return stamps;
}

Term read_paths_run(Env e, Term *fields, IoWork *w) {
  static bool initialized;
  if (!initialized) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    initialized = true;
  }
  Term paths = fields[0], stamps = term_pak(CID(Nil), 0);
  while (term_aux(paths) == CID(Con)) {
    Term pair[2];
    spare_free(e, cls_fit(2), ctr_take(e, paths, 2, pair));
    uint64_t length;
    char *path = io_cstr(e, pair[0], &length);
    if (!io_nul(path, length)) stamps = bwf_walk(e, path, stamps, true);
    free(path);
    paths = pair[1];
  }
  armed = true;
  return stamps;
}

static void __attribute__((constructor)) bwf_snapshot_register(void) {
  io_eff(CID(read_paths), read_paths_run);
}
