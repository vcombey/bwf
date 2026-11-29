#include <sys/stat.h>

Term is_file_run(Env e, Term *fields, IoWork *w) {
  uint64_t size;
  char *path = io_cstr(e, fields[0], &size);
  struct stat info;
  bool regular = !io_nul(path, size) && stat(path, &info) == 0 && S_ISREG(info.st_mode);
  free(path);
  return term_pak(regular ? CID(True) : CID(False), 0);
}

static void __attribute__((constructor)) bwf_file_register(void) {
  io_eff(CID(is_file), is_file_run);
}
