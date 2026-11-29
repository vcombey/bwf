static const char *(*bwf_track_scope)(IoWork *, unsigned);
static Term tracking_run(Env e, Term *f, IoWork *w) {
  unsigned op = (unsigned)f[0];
  const char *answer = bwf_track_scope ? bwf_track_scope(w, op) : (op == 0 ? "*" : "");
  return io_str(e, answer, strlen(answer));
}
static void __attribute__((constructor)) tracking_use(void) {
#ifdef CID_UNIT
  io_eff(CID_TRACKING, tracking_run, 0);
#else
  io_eff(CID(tracking), tracking_run);
#endif
}
