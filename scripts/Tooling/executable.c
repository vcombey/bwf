#include <sys/stat.h>

Term executable_run(Env e, Term *fields, IoWork *w) {
  uint64_t size;
  char *path = io_cstr(e, fields[0], &size);
  struct stat info;
  bool found = !io_nul(path, size) && stat(path, &info) == 0 &&
    S_ISREG(info.st_mode) && access(path, X_OK) == 0;
  free(path);
  return term_pak(found ? CID(True) : CID(False), 0);
}

static void __attribute__((constructor)) bwf_executable_register(void) {
  io_eff(CID(executable), executable_run);
}
