#include <spawn.h>
#include <sys/stat.h>
#include <sys/wait.h>

extern char **environ;

typedef struct BwfDirectory {
  char *path;
  struct BwfDirectory *next;
} BwfDirectory;

static BwfDirectory *bwf_directories;

static void bwf_cleanup_directories(void) {
  while (bwf_directories) {
    BwfDirectory *directory = bwf_directories;
    bwf_directories = directory->next;
    char *const argv[] = {"/bin/rm", "-rf", "--", directory->path, NULL};
    pid_t child;
    if (posix_spawn(&child, argv[0], NULL, NULL, argv, environ) == 0) {
      while (waitpid(child, NULL, 0) < 0 && errno == EINTR) {}
    }
    free(directory->path);
    free(directory);
  }
}

Term temporary_directory_run(Env e, Term *fields, IoWork *w) {
  uint64_t size;
  char *prefix = io_cstr(e, fields[0], &size);
  if (io_nul(prefix, size)) {
    free(prefix);
    return io_fail(e, EINVAL, "Invalid temporary directory path");
  }
  char *path = io_mem(realloc(prefix, size + sizeof("XXXXXXXX")));
  memcpy(path + size, "XXXXXXXX", sizeof("XXXXXXXX"));
  if (!mkdtemp(path)) {
    int error = errno;
    free(path);
    return io_fail(e, error, "Could not create temporary directory");
  }
  if (!bwf_directories) atexit(bwf_cleanup_directories);
  BwfDirectory *directory = io_mem(malloc(sizeof(*directory)));
  *directory = (BwfDirectory){path, bwf_directories};
  bwf_directories = directory;
  return io_done(e, io_str(e, path, strlen(path)));
}

static void __attribute__((constructor)) bwf_temp_register(void) {
  io_eff(CID(temporary_directory), temporary_directory_run);
}
