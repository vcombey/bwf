#include <spawn.h>
#include <sys/wait.h>

extern char **environ;

static char **bwf_argv(Env env, Term args, int *error) {
  size_t count = 0, capacity = 8;
  char **argv = io_mem(calloc(capacity, sizeof(*argv)));

  while (term_aux(args) == CID(Con)) {
    Term pair[2];
    spare_free(env, cls_fit(2), ctr_take(env, args, 2, pair));
    if (count + 1 == capacity) {
      capacity *= 2;
      argv = io_mem(realloc(argv, capacity * sizeof(*argv)));
    }
    u64 size;
    argv[count] = io_cstr(env, pair[0], &size);
    if (io_nul(argv[count], size)) *error = EINVAL;
    ++count;
    args = pair[1];
  }
  argv[count] = NULL;
  if (!count || !argv[0][0]) *error = EINVAL;
  return argv;
}

static void bwf_free_argv(char **argv) {
  for (char **arg = argv; *arg; ++arg) free(*arg);
  free(argv);
}

static Term bwf_invoke(Env env, Term *fields, IoWork *work) {
  int error = 0, status = 0;
  char **argv = bwf_argv(env, fields[0], &error);
  if (!error && term_aux(fields[1]) == CID(True)) {
    execvp(argv[0], argv);
    error = errno;
  } else if (!error) {
    pid_t child;
    error = posix_spawnp(&child, argv[0], NULL, NULL, argv, environ);
    if (!error) {
      pid_t result;
      do { result = waitpid(child, &status, 0); } while (result < 0 && errno == EINTR);
      if (result < 0) error = errno;
      else status = WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
    }
  }
  bwf_free_argv(argv);
  return error ? io_fail(env, error, strerror(error)) : io_done(env, (Term)status);
}

// A worker owns stdin/stdout pipes. Other children must never inherit their writer:
// EOF is also the PostgreSQL supervisor's owner-death notification.
static int bwf_pipe(int fds[2]) {
  if (pipe(fds) < 0) return errno;
  for (int i = 0; i < 2; ++i) {
    if (fds[i] <= STDERR_FILENO) {
      int copy = fcntl(fds[i], F_DUPFD_CLOEXEC, STDERR_FILENO + 1);
      if (copy < 0) return errno;
      close(fds[i]);
      fds[i] = copy;
    } else if (fcntl(fds[i], F_SETFD, FD_CLOEXEC) < 0) return errno;
  }
  return 0;
}

static Term bwf_open_channel(Env env, Term *fields, IoWork *work) {
  int error = 0, tx[2] = {-1, -1}, rx[2] = {-1, -1};
  char **argv = bwf_argv(env, fields[0], &error);
  pid_t pid = 0;
  if (!error) error = bwf_pipe(tx);
  if (!error) error = bwf_pipe(rx);
  posix_spawn_file_actions_t actions;
  if (!error && !(error = posix_spawn_file_actions_init(&actions))) {
    error = posix_spawn_file_actions_adddup2(&actions, tx[0], STDIN_FILENO);
    if (!error) error = posix_spawn_file_actions_adddup2(&actions, rx[1], STDOUT_FILENO);
    if (!error) error = posix_spawnp(&pid, argv[0], &actions, NULL, argv, environ);
    posix_spawn_file_actions_destroy(&actions);
  }
  bwf_free_argv(argv);
  if (tx[0] >= 0) close(tx[0]);
  if (rx[1] >= 0) close(rx[1]);
  if (error) {
    if (tx[1] >= 0) close(tx[1]);
    if (rx[0] >= 0) close(rx[0]);
    return io_fail(env, error, strerror(error));
  }
  return io_done(env, io_tup(env, pid, io_tup(env, io_hand(tx[1]), io_hand(rx[0]))));
}

static Term bwf_wait_child(Env env, Term *fields, IoWork *work) {
  int status = 0;
  pid_t pid;
  do { pid = waitpid((pid_t)fields[0], &status, 0); } while (pid < 0 && errno == EINTR);
  return pid < 0 ? io_fail(env, errno, strerror(errno)) :
    io_done(env, WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status));
}

static void __attribute__((constructor)) bwf_register_process(void) {
#ifdef CID(invoke)
  io_eff(CID(invoke), bwf_invoke);
#endif
#ifdef CID(open_channel)
  io_eff(CID(open_channel), bwf_open_channel);
#endif
#ifdef CID(wait_child)
  io_eff(CID(wait_child), bwf_wait_child);
#endif
}
