#include <dirent.h>
#include <sys/stat.h>

static Term bwf_stamp(Env e, const char *path, const struct stat *info, Term stamps) {
#ifdef __APPLE__
  struct timespec modified = info->st_mtimespec, changed = info->st_ctimespec;
#else
  struct timespec modified = info->st_mtim, changed = info->st_ctim;
#endif
  char identity[192];
  int len = snprintf(identity, sizeof(identity), "%ju/%ju/%jd/%jd/%ld/%jd/%ld",
    (uintmax_t)info->st_dev, (uintmax_t)info->st_ino, (intmax_t)info->st_size,
    (intmax_t)modified.tv_sec, modified.tv_nsec, (intmax_t)changed.tv_sec, changed.tv_nsec);
  Term item = io_node(e, CID(Stamp), io_str(e, path, strlen(path)), io_str(e, identity, (size_t)len));
  return io_node(e, CID(Con), item, stamps);
}

static Term bwf_walk(Env e, const char *path, Term stamps, bool recursive) {
  struct stat info;
  if (lstat(path, &info) != 0) return stamps;
  if (S_ISLNK(info.st_mode)) {
    return stat(path, &info) == 0 && S_ISREG(info.st_mode) ? bwf_stamp(e, path, &info, stamps) : stamps;
  }
  if (S_ISREG(info.st_mode)) return bwf_stamp(e, path, &info, stamps);
  if (!S_ISDIR(info.st_mode) || !recursive) return stamps;
  DIR *directory = opendir(path);
  if (!directory) return stamps;
  size_t length = strlen(path);
  bool descend = length < 12 || strcmp(path + length - 12, "/scripts/bun") != 0;
  struct dirent *entry;
  while ((entry = readdir(directory))) {
    if (!strcmp(entry->d_name, ".") || !strcmp(entry->d_name, "..")) continue;
    char *child = NULL;
    if (asprintf(&child, "%s/%s", path, entry->d_name) < 0) continue;
    stamps = bwf_walk(e, child, stamps, descend);
    free(child);
  }
  closedir(directory);
  return stamps;
}

Term read_paths_run(Env e, Term *fields, IoWork *w) {
  static bool initialized;
  if (!initialized) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    initialized = true;
  }
  Term paths = fields[0], stamps = term_pak(CID(Nil), 0);
  while (term_aux(paths) == CID(Con)) {
    Term pair[2];
    spare_free(e, cls_fit(2), ctr_take(e, paths, 2, pair));
    uint64_t length;
    char *path = io_cstr(e, pair[0], &length);
    if (!io_nul(path, length)) stamps = bwf_walk(e, path, stamps, true);
    free(path);
    paths = pair[1];
  }
  return stamps;
}

static void __attribute__((constructor)) bwf_snapshot_register(void) {
  io_eff(CID(read_paths), read_paths_run);
}
