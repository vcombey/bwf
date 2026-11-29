#ifndef CID_UNIT
#define CID_CON CID(Con)
#endif

// A packed list of PostgreSQL relation names, terminated by an empty name.
static const char *(*bwf_track_scope)(IoWork *, unsigned, const char *, size_t);
static Term tracking_run(Env e, Term *f, IoWork *w) {
  size_t used = 0;
  char *names = NULL;
  Term tables = f[1];
  while (term_aux(tables) == CID_CON) {
    Term cell[2];
    spare_free(e, cls_fit(2), ctr_take(e, tables, 2, cell));
    tables = cell[1];
    uint64_t len;
    char *name = io_cstr(e, cell[0], &len);
    names = io_mem(realloc(names, used + len + 2));
    memcpy(names + used, name, len + 1);
    used += len + 1;
    names[used] = 0;
    free(name);
  }
  unsigned op = (unsigned)f[0];
  const char *answer = bwf_track_scope ? bwf_track_scope(w, op, names ? names : "", used + 1) : (op == 0 ? "*" : "");
  free(names);
  return io_str(e, answer, strlen(answer));
}
static void __attribute__((constructor)) tracking_use(void) {
#ifdef CID_UNIT
  io_eff(CID_TRACKING, tracking_run, 0);
#else
  io_eff(CID(tracking), tracking_run);
#endif
}
