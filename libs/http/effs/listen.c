Term listen_run(Env e, Term* f, IoWork* w) {
  uint64_t n; char* host = io_cstr(e, f[0], &n);
  struct sockaddr_in at; int fd = -1, code = 0;
  if (io_nul(host, n) || io_sys_addr(host, (uint32_t)f[1], &at) < 0) code = EINVAL;
  else {
    fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) code = errno;
    else {
      int one = 1; setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
      if (bind(fd, (struct sockaddr*)&at, sizeof(at)) < 0 || listen(fd, 128) < 0 || fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK) < 0) code = errno;
    }
  }
  free(host);
  if (code) { if (fd >= 0) close(fd); return io_fail(e, code, "HTTP listen failed"); }
  return io_done(e, io_hand(fd));
}
static void __attribute__((constructor)) listen_use(void) {
#ifdef CID_UNIT
  io_eff(CID_LISTEN, listen_run, 0);
#else
  io_eff(CID(listen), listen_run);
#endif
}
