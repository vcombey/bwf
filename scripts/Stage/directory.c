#include <sys/stat.h>

static Term directory_run(Env e, Term *fields, IoWork *w) {
  uint64_t size;
  char *path = io_cstr(e, fields[0], &size);
  struct stat info;
  bool found = !io_nul(path, size) && stat(path, &info) == 0 && S_ISDIR(info.st_mode);
  free(path);
  return term_pak(found ? CID(True) : CID(False), 0);
}

static void __attribute__((constructor)) bwf_directory_register(void) {
  io_eff(CID(directory), directory_run);
}
