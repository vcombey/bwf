// Own native resources for the lifetime of the Bend build database worker.
#include <poll.h>
#include <signal.h>
#include <spawn.h>
#include <sys/wait.h>
#include <time.h>

extern char **environ;

static char build_directory[sizeof("/tmp/bwf-sql-XXXXXXXX")];
static bool build_registered;
static pid_t build_child;
static bool build_initializing;
static volatile sig_atomic_t build_stopping;

static void build_signal(int signal_number) {
  (void)signal_number;
  build_stopping = 1;
}

static pid_t build_reap(int *status, int flags) {
  pid_t result;
  do { result = waitpid(build_child, status, flags); } while (result < 0 && errno == EINTR);
  return result;
}

static void build_cleanup(void) {
  if (build_child > 0) {
    int status;
    // The child owns its process group. The recorded PID stays reserved
    // until waitpid reaps it, including when it has already exited.
    if (build_initializing) kill(-build_child, SIGTERM);
    else kill(build_child, SIGINT);
    for (unsigned attempt = 0; attempt < 100; ++attempt) {
      if (build_reap(&status, WNOHANG) != 0) {
        build_child = 0;
        break;
      }
      const struct timespec delay = {0, 50000000};
      nanosleep(&delay, NULL);
    }
    if (build_child > 0) {
      kill(-build_child, SIGKILL);
      build_reap(&status, 0);
    }
  }
  build_child = 0;
  if (!*build_directory) return;
  pid_t remover;
  char *const argv[] = {"/bin/rm", "-rf", "--", build_directory, NULL};
  if (posix_spawn(&remover, argv[0], NULL, NULL, argv, environ) == 0) {
    while (waitpid(remover, NULL, 0) < 0 && errno == EINTR) {}
  }
  *build_directory = 0;
}

Term release_run(Env e, Term *fields, IoWork *w) {
  build_cleanup();
  return term_pak(CID(Unit), 0);
}

Term private_directory_run(Env e, Term *fields, IoWork *w) {
  if (*build_directory) return io_fail(e, 1, "Build directory already in use");
  strcpy(build_directory, "/tmp/bwf-sql-XXXXXXXX");
  if (!mkdtemp(build_directory)) {
    *build_directory = 0;
    return io_fail(e, 1, "Could not create the build database directory");
  }
  if (build_registered) return io_done(e, io_str(e, build_directory, strlen(build_directory)));
  atexit(build_cleanup);
  build_registered = true;
  // The owner reads the socket directory before it closes our stdin.
  setvbuf(stdout, NULL, _IOLBF, 0);
  struct sigaction action = {0};
  action.sa_handler = build_signal;
  sigemptyset(&action.sa_mask);
  sigaction(SIGTERM, &action, NULL);
  sigaction(SIGINT, &action, NULL);
  return io_done(e, io_str(e, build_directory, strlen(build_directory)));
}

Term start_child_run(Env e, Term *fields, IoWork *w) {
  uint64_t size;
  char *log = io_cstr(e, fields[0], &size);
  int valid = !io_nul(log, size);
  char *argv[24] = {io_cstr(e, fields[1], &size)};
  valid = valid && !io_nul(argv[0], size);
  size_t count = 1;
  Term tail = fields[2];
  while (valid && count < sizeof(argv) / sizeof(*argv) - 1) {
    if (term_aux(tail) == CID(Nil)) break;
    Term pair[2];
    spare_free(e, cls_fit(2), ctr_take(e, tail, 2, pair));
    argv[count] = io_cstr(e, pair[0], &size);
    valid = !io_nul(argv[count++], size);
    tail = pair[1];
  }
  if (term_aux(tail) != CID(Nil)) valid = 0;
  int error = EINVAL;
  if (valid && !build_child) {
    posix_spawn_file_actions_t files;
    posix_spawnattr_t attributes;
    error = posix_spawn_file_actions_init(&files);
    if (!error) {
      error = posix_spawnattr_init(&attributes);
      if (!error) {
        error = posix_spawn_file_actions_addopen(&files, STDIN_FILENO, "/dev/null", O_RDONLY, 0);
        if (!error) error = posix_spawn_file_actions_addopen(&files, STDOUT_FILENO, log, O_WRONLY | O_CREAT | O_APPEND, 0600);
        if (!error) error = posix_spawn_file_actions_adddup2(&files, STDOUT_FILENO, STDERR_FILENO);
        if (!error) error = posix_spawnattr_setflags(&attributes, POSIX_SPAWN_SETPGROUP);
        if (!error) error = posix_spawnattr_setpgroup(&attributes, 0);
        if (!error) error = posix_spawn(&build_child, argv[0], &files, &attributes, argv, environ);
        if (!error) build_initializing = term_aux(fields[3]) == CID(True);
        posix_spawnattr_destroy(&attributes);
      }
      posix_spawn_file_actions_destroy(&files);
    }
  }
  free(log);
  for (size_t i = 0; i < count; ++i) free(argv[i]);
  return error ? io_fail(e, 1, "Could not launch a build database process") : io_done(e, term_pak(CID(Unit), 0));
}

Term child_status_run(Env e, Term *fields, IoWork *w) {
  if (!build_child) return io_box(e, CID(Some), 1);
  int status;
  pid_t result = build_reap(&status, WNOHANG);
  if (result == 0) return term_pak(CID(None), 0);
  build_child = 0;
  return io_box(e, CID(Some), result > 0 && WIFEXITED(status) ? WEXITSTATUS(status) : 1);
}

Term owner_gone_run(Env e, Term *fields, IoWork *w) {
  struct pollfd pipe = {STDIN_FILENO, POLLIN, 0};
  int ready = build_stopping || poll(&pipe, 1, (int)fields[0]) != 0;
  return term_pak(ready ? CID(True) : CID(False), 0);
}

static void __attribute__((constructor)) build_supervisor_register(void) {
  io_eff(CID(release), release_run);
  io_eff(CID(private_directory), private_directory_run);
  io_eff(CID(start_child), start_child_run);
  io_eff(CID(child_status), child_status_run);
  io_eff(CID(owner_gone), owner_gone_run);
}
