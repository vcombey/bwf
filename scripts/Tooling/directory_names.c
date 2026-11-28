#include <dirent.h>

Term directory_names_run(Env e, Term *fields, IoWork *w) {
  uint64_t size;
  char *path = io_cstr(e, fields[0], &size);
  DIR *directory = io_nul(path, size) ? NULL : opendir(path);
  free(path);
  Term names = term_pak(CID(Nil), 0);
  if (directory) {
    struct dirent *entry;
    while ((entry = readdir(directory))) {
      const char *name = entry->d_name;
      if (strcmp(name, ".") && strcmp(name, "..")) {
        names = io_node(e, CID(Con), io_str(e, name, strlen(name)), names);
      }
    }
    closedir(directory);
  }
  return names;
}

static void __attribute__((constructor)) bwf_directory_register(void) {
  io_eff(CID(directory_names), directory_names_run);
}
