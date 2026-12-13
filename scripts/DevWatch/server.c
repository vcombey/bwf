// Own the development server while the Bend watcher is alive.
#include <poll.h>
#include <signal.h>
#include <spawn.h>
#include <sys/wait.h>
#include <time.h>

extern char **environ;
extern void bwf_wait_for_edit(void);
static pid_t server_pid;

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

Term monitor_server_run(Env e, Term *fields, IoWork *w) {
  struct pollfd owner = {STDIN_FILENO, POLLIN, 0};
  if (poll(&owner, 1, 0) > 0 && owner.revents & (POLLIN | POLLHUP | POLLERR | POLLNVAL)) return 1;
  if (server_pid <= 0) return 0;
  int status;
  pid_t pid = reap_server(&status, WNOHANG);
  if (pid == 0) return 0;
  server_pid = 0;
  return pid < 0 ? 3 : 2 + (WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status));
}

static void __attribute__((constructor)) register_dev_server(void) {
  atexit(stop_server);
  io_eff(CID(restart_server), restart_server_run);
  io_eff(CID(monitor_server), monitor_server_run);
  io_eff(CID(wait_for_edit), wait_for_edit_run);
}
