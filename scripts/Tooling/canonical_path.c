Term canonical_path_run(Env e, Term *fields, IoWork *w) {
  uint64_t size;
  char *path = io_cstr(e, fields[0], &size);
  char *resolved = io_nul(path, size) ? NULL : realpath(path, NULL);
  Term output = resolved ? io_str(e, resolved, strlen(resolved)) : io_str(e, path, size);
  free(resolved);
  free(path);
  return output;
}

static void __attribute__((constructor)) bwf_path_register(void) {
  io_eff(CID(canonical_path), canonical_path_run);
}
