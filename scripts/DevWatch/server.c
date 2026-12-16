// Own the development server while the Bend watcher is alive.
#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <poll.h>
#include <signal.h>
#include <spawn.h>
#include <sys/wait.h>
#include <time.h>

extern char **environ;
extern void bwf_wait_for_edit(void);
static pid_t server_pid;
static int listener = -1;

// Bind once. The watcher keeps its copy while the application is replaced.
// Only the server (never the compiler or the database) receives descriptor 4.
static Term reserve_listener_run(Env e, Term *fields, IoWork *w) {
  const char *requested = getenv("BWF_PORT");
  unsigned port = 18088;
  if (requested) {
    unsigned long value = strtoul(requested, NULL, 10);
    if (!value || value > 65535 || requested[strspn(requested, "0123456789")])
      return io_fail(e, EINVAL, "BWF_PORT must be an integer from 1 to 65535");
    port = (unsigned)value;
  }
  struct sockaddr_in addr = {0};
  addr.sin_family = AF_INET;
  addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  for (;; ++port) {
    // With SO_REUSEADDR two processes can both bind before either listens.
    // Treat either conflict as a lost race and start with a fresh socket.
    listener = socket(AF_INET, SOCK_STREAM, 0);
    if (listener < 0) return io_fail(e, errno, strerror(errno));
    int one = 1;
    if (setsockopt(listener, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one)) ||
        fcntl(listener, F_SETFD, FD_CLOEXEC) ||
        fcntl(listener, F_SETFL, fcntl(listener, F_GETFL) | O_NONBLOCK))
      return io_fail(e, errno, strerror(errno));
    addr.sin_port = htons(port);
    if (!bind(listener, (struct sockaddr *)&addr, sizeof(addr)) && !listen(listener, 512)) break;
    int error = errno;
    close(listener);
    listener = -1;
    if (error != EADDRINUSE) return io_fail(e, error, strerror(error));
    if (requested || port == 65535) {
      fprintf(stderr, "Port %u is already in use. Unset BWF_PORT and run bwf dev without --port for automatic selection.\n", port);
      return io_fail(e, EADDRINUSE, "Cannot reserve the development port");
    }
  }
  if (!requested && port != 18088)
    fprintf(stderr, "Bwf dev: port 18088 is busy, using %u instead.\n", port);
  char value[8];
  snprintf(value, sizeof(value), "%u", port);
  if (setenv("BWF_PORT", value, 1) || setenv("BWF_DEV_LISTENER", "4", 1))
    return io_fail(e, errno, strerror(errno));
  return io_done(e, term_pak(CID(Unit), 0));
}

static Term wait_for_edit_run(Env e, Term *fields, IoWork *w) {
  bwf_wait_for_edit();
  return term_pak(CID(Unit), 0);
}

static pid_t reap_server(int *status, int flags) {
  pid_t result;
  do { result = waitpid(server_pid, status, flags); } while (result < 0 && errno == EINTR);
  return result;
}

static void stop_server(void) {
  if (server_pid <= 0) return;
  kill(server_pid, SIGTERM);
  int status;
  // Reap fast exits promptly while preserving the three-second grace period.
  for (int elapsed = 0; elapsed < 3000; ) {
    if (reap_server(&status, WNOHANG) != 0) { server_pid = 0; return; }
    int delay = elapsed < 50 ? 2 : 50;
    nanosleep(&(struct timespec){0, delay * 1000000L}, NULL);
    elapsed += delay;
  }
  kill(server_pid, SIGKILL);
  reap_server(&status, 0);
  server_pid = 0;
}

Term restart_server_run(Env e, Term *fields, IoWork *w) {
  uint64_t pn, an;
  char *program = io_cstr(e, fields[0], &pn);
  char *arg = io_cstr(e, fields[1], &an);
  int err = EINVAL;
  if (pn && !io_nul(program, pn) && !io_nul(arg, an)) {
    stop_server();
    posix_spawn_file_actions_t actions;
    err = posix_spawn_file_actions_init(&actions);
    if (!err) {
      err = posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0);
      if (!err) err = posix_spawn_file_actions_adddup2(&actions, (int)fields[2], STDOUT_FILENO);
      if (!err) err = posix_spawn_file_actions_adddup2(&actions, listener, 4);
      if (!err) {
        char *args[] = {program, an ? arg : NULL, NULL};
        pid_t pid;
        err = posix_spawnp(&pid, program, &actions, NULL, args, environ);
        if (!err) server_pid = pid;
      }
      posix_spawn_file_actions_destroy(&actions);
    }
  }
  free(program);
  free(arg);
  return err ? io_fail(e, 1, strerror(err)) : io_done(e, term_pak(CID(Unit), 0));
}

static bool file_changed(const char *path, struct stat *previous) {
  struct stat info;
  if (stat(path, &info)) memset(&info, 0, sizeof(info));
  bool changed = info.st_ino != previous->st_ino || info.st_size != previous->st_size;
#ifdef __APPLE__
  changed |= memcmp(&previous->st_mtimespec, &info.st_mtimespec, sizeof(struct timespec)) != 0;
#else
  changed |= memcmp(&previous->st_mtim, &info.st_mtim, sizeof(struct timespec)) != 0;
#endif
  *previous = info;
  return changed;
}

// Leave the listener reserved while the development database changes names.
static bool resetting(void) {
  FILE *file = fopen(".bwf/db-reset.pid", "r");
  if (!file) return false;
  int pid = 0;
  int parsed = fscanf(file, "%d", &pid);
  fclose(file);
  return parsed == 1 && pid > 1 && kill(pid, 0) == 0;
}

Term monitor_server_run(Env e, Term *fields, IoWork *w) {
  struct pollfd owner = {STDIN_FILENO, POLLIN, 0};
  if (poll(&owner, 1, 0) > 0 && owner.revents & (POLLIN | POLLHUP | POLLERR | POLLNVAL)) return 1;
  static struct stat fixtures, generation;
  static bool initialized;
  const char *path = getenv("BWF_FIXTURE_PATH");
  if (path && file_changed(path, &fixtures) && initialized)
    fprintf(stderr, "Fixtures.sql changed. Run bwf db reset to replace local data with these fixtures.\n");
  bool reset = file_changed(".bwf/db-generation", &generation) && initialized;
  initialized = true;
  if (server_pid <= 0) return 0;
  if (reset || resetting()) {
    stop_server();
    while (resetting()) {
      if (poll(&owner, 1, 50) > 0) return 1;
    }
    file_changed(".bwf/db-generation", &generation);
    return UINT32_MAX;
  }
  int status;
  pid_t pid = reap_server(&status, WNOHANG);
  if (pid == 0) return 0;
  server_pid = 0;
  return pid < 0 ? 3 : 2 + (WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status));
}

static void __attribute__((constructor)) register_dev_server(void) {
  atexit(stop_server);
  io_eff(CID(reserve_listener), reserve_listener_run);
  io_eff(CID(restart_server), restart_server_run);
  io_eff(CID(monitor_server), monitor_server_run);
  io_eff(CID(wait_for_edit), wait_for_edit_run);
}
