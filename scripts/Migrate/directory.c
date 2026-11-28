#include <dirent.h>
Term directory_entries_run(Env e, Term *fields, IoWork *w) {
  uint64_t len;
  char *path = io_cstr(e, fields[0], &len);
  DIR *dir = io_nul(path, len) ? NULL : opendir(path);
  free(path);
  if (!dir) return io_fail(e, 1, "Cannot open migrations directory");
  Term names = term_pak(CID(Nil), 0);
  int error;
  for (;;) {
    errno = 0;
    struct dirent *entry = readdir(dir);
    if (!entry) { error = errno; break; }
    names = io_node(e, CID(Con), io_str(e, entry->d_name, strlen(entry->d_name)), names);
  }
  closedir(dir);
  return error ? io_fail(e, 1, "Cannot list migrations directory") : io_done(e, names);
}
static void __attribute__((constructor)) directory_entries_register(void) {
  io_eff(CID(directory_entries), directory_entries_run);
}

#include <sys/stat.h>
Term same_directory_run(Env e, Term *fields, IoWork *w) {
  uint64_t al, bl;
  char *a = io_cstr(e, fields[0], &al);
  char *b = io_cstr(e, fields[1], &bl);
  struct stat left, right;
  int same = !io_nul(a, al) && !io_nul(b, bl) && stat(a, &left) == 0 && stat(b, &right) == 0
    && S_ISDIR(left.st_mode) && left.st_dev == right.st_dev && left.st_ino == right.st_ino;
  free(a);
  free(b);
  return term_pak(same ? CID(True) : CID(False), 0);
}
static void __attribute__((constructor)) same_directory_register(void) {
  io_eff(CID(same_directory), same_directory_run);
}
