#include <arpa/inet.h>
#include <sys/socket.h>

static Term bwf_free_port(Env e, Term *fields, IoWork *w) {
  int fd = socket(AF_INET, SOCK_STREAM, 0);
  if (fd < 0) return io_fail(e, errno, "Could not allocate a test socket");
  struct sockaddr_in addr = {.sin_family = AF_INET, .sin_addr.s_addr = htonl(INADDR_LOOPBACK)};
  socklen_t len = sizeof(addr);
  int ok = bind(fd, (struct sockaddr *)&addr, sizeof(addr)) == 0 &&
           getsockname(fd, (struct sockaddr *)&addr, &len) == 0;
  int saved = errno;
  close(fd);
  return ok ? io_done(e, ntohs(addr.sin_port)) : io_fail(e, saved, "Could not choose a test port");
}

static void __attribute__((constructor)) bwf_register_free_port(void) {
  io_eff(CID(free_port), bwf_free_port);
}
