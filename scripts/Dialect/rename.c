#include <errno.h>

Term rename_run(Env e, Term *fields, IoWork *w) {
  uint64_t source_size, destination_size;
  char *source = io_cstr(e, fields[0], &source_size);
  char *destination = io_cstr(e, fields[1], &destination_size);
  uint32_t status = EINVAL;
  if (!io_nul(source, source_size) && !io_nul(destination, destination_size)) {
    status = rename(source, destination) == 0 ? 0 : errno;
  }
  free(destination);
  free(source);
  return (Term)status;
}

static void __attribute__((constructor)) bwf_rename_register(void) {
  io_eff(CID(rename), rename_run);
}
