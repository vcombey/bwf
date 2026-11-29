// PostgreSQL LISTEN wakes the affected Bend render activations. Only their owners write to sockets.
#include <dlfcn.h>
#include <poll.h>
#include <pthread.h>
#include <time.h>

typedef struct pg_conn ArConnection;
typedef struct pg_result ArResult;
typedef struct { char *channel; int pid; char *payload; } ArNotify;
static struct {
  ArConnection *(*connect)(const char *const *, const char *const *, int);
  int (*status)(const ArConnection *);
  ArResult *(*exec)(ArConnection *, const char *);
  int (*result_status)(const ArResult *);
  void (*clear)(ArResult *);
  void (*finish)(ArConnection *);
  int (*socket)(const ArConnection *);
  int (*consume)(ArConnection *);
  ArNotify *(*next)(ArConnection *);
  void (*release)(void *);
} ar_pg;

static pthread_once_t ar_pg_once = PTHREAD_ONCE_INIT;
static int ar_loaded;

static void ar_load(void) {
  const char *paths[] = {getenv("BWF_LIBPQ"), "libpq.dylib", "/opt/homebrew/opt/libpq/lib/libpq.dylib", "libpq.so.5"};
  void *lib = NULL;
  for (unsigned i = 0; i < 4 && !lib; ++i)
    if (paths[i]) lib = dlopen(paths[i], RTLD_NOW | RTLD_LOCAL);
  if (!lib) return;
#define AR_LOAD(member, name) if (!(*(void **)(&ar_pg.member) = dlsym(lib, name))) { dlclose(lib); return; }
  AR_LOAD(connect, "PQconnectdbParams"); AR_LOAD(status, "PQstatus");
  AR_LOAD(exec, "PQexec"); AR_LOAD(result_status, "PQresultStatus"); AR_LOAD(clear, "PQclear");
  AR_LOAD(finish, "PQfinish"); AR_LOAD(socket, "PQsocket"); AR_LOAD(consume, "PQconsumeInput");
  AR_LOAD(next, "PQnotifies"); AR_LOAD(release, "PQfreemem");
#undef AR_LOAD
  ar_loaded = 1;
}

enum { AR_LIMIT = 256, AR_TABLES = 64 };
typedef struct {
  IoWork *owner;
  int fd, wake[2], dirty, collecting, wildcard;
  size_t nreads, used;
  char reads[AR_TABLES][64], previous[65];
  unsigned char control[131]; // A masked RFC 6455 control frame is at most 131 bytes.
  uint64_t ping, pong;
} ArClient;

static pthread_mutex_t ar_mutex = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t ar_wake = PTHREAD_COND_INITIALIZER;
static ArClient *ar_clients[AR_LIMIT];
static size_t ar_count;
static char *ar_database;
static void (*bwf_observe_read)(IoWork *, const char *);

static ArClient *ar_find(IoWork *owner) {
  for (size_t i = 0; i < ar_count; i++)
    if (ar_clients[i]->owner == owner) return ar_clients[i];
  return NULL;
}

static int ar_reads(ArClient *s, const char *name) {
  for (size_t i = 0; i < s->nreads; i++)
    if (!strcmp(s->reads[i], name)) return 1;
  return 0;
}

static void ar_observe(IoWork *owner, const char *name) {
  pthread_mutex_lock(&ar_mutex);
  ArClient *s = ar_find(owner);
  if (s && s->collecting && !s->wildcard && !ar_reads(s, name)) {
    if (!strcmp(name, "*") || strlen(name) >= sizeof(s->reads[0]) || s->nreads == AR_TABLES)
      s->wildcard = 1;
    else strcpy(s->reads[s->nreads++], name);
  }
  pthread_mutex_unlock(&ar_mutex);
}

#ifdef CID_IO_SPAWN
// A child activation can read tables after the parent yields. Keep a conservative
// subscription for renders that actually fork, without attributing other users' reads.
static Effect ar_original_spawn;
static Term ar_spawn(Env e, Term *f, IoWork *w) {
  ar_observe(w, "*");
  return ar_original_spawn(e, f, w);
}
#endif

// Coalesce before waking. Changes during a render must survive snapshot publication.
static void ar_changed(const char *table) {
  pthread_mutex_lock(&ar_mutex);
  for (size_t i = 0; i < ar_count; i++) {
    ArClient *s = ar_clients[i];
    if (!s->dirty && (!table || s->collecting || s->wildcard || ar_reads(s, table))) {
      s->dirty = 1;
      char byte = 1;
      ssize_t n;
      do n = write(s->wake[1], &byte, 1); while (n < 0 && errno == EINTR);
    }
  }
  pthread_mutex_unlock(&ar_mutex);
}

static void ar_listen(ArConnection *conn) {
  ArResult *result = ar_pg.exec(conn, "LISTEN bwf_table_changed");
  int listening = result && ar_pg.result_status(result) == 1;
  if (result) ar_pg.clear(result);
  if (!listening) return;
  ar_changed(NULL); // Close the gap before LISTEN became effective, including reconnects.
  struct pollfd pg = {.fd = ar_pg.socket(conn), .events = POLLIN};
  for (;;) {
    int n = poll(&pg, 1, 5000);
    if (n < 0 && errno == EINTR) continue;
    if (n < 0 || (pg.revents & (POLLHUP | POLLERR | POLLNVAL))) break;
    if (n && !ar_pg.consume(conn)) break;
    ArNotify *notice;
    while ((notice = ar_pg.next(conn))) {
      ar_changed(notice->payload);
      ar_pg.release(notice);
    }
    pthread_mutex_lock(&ar_mutex);
    int active = ar_count != 0;
    pthread_mutex_unlock(&ar_mutex);
    if (!active) break;
  }
}

static void *ar_worker(void *database) {
  const char *keys[] = {"dbname", "connect_timeout", NULL};
  const char *values[] = {database, "5", NULL};
  for (;;) {
    pthread_mutex_lock(&ar_mutex);
    while (!ar_count) pthread_cond_wait(&ar_wake, &ar_mutex);
    pthread_mutex_unlock(&ar_mutex);
    ArConnection *conn = ar_pg.connect(keys, values, 1);
    if (conn && ar_pg.status(conn) == 0) ar_listen(conn);
    if (conn) ar_pg.finish(conn);
    sleep(1);
  }
  return NULL;
}

static ArClient *ar_join(IoWork *owner, int fd, const char *database) {
  ArClient *s = calloc(1, sizeof(*s));
  if (!s || pipe(s->wake)) { free(s); return NULL; }
  for (int i = 0; i < 2; ++i) {
    if (fcntl(s->wake[i], F_SETFL, O_NONBLOCK) < 0 || fcntl(s->wake[i], F_SETFD, FD_CLOEXEC) < 0)
      goto failed;
  }
  pthread_once(&ar_pg_once, ar_load);
  pthread_mutex_lock(&ar_mutex);
  if (!ar_database && ar_loaded) {
    pthread_t thread;
    char *copy = strdup(database);
    if (copy && !pthread_create(&thread, NULL, ar_worker, copy)) {
      ar_database = copy;
      pthread_detach(thread);
    } else free(copy);
  }
  if (!ar_database || strcmp(ar_database, database) || ar_count == AR_LIMIT) {
    pthread_mutex_unlock(&ar_mutex);
    goto failed;
  }
#ifdef CID_IO_SPAWN
  if (!ar_original_spawn) {
    ar_original_spawn = io_eff_rows[CID_IO_SPAWN].run;
    io_eff_rows[CID_IO_SPAWN].run = ar_spawn;
  }
#endif
  s->owner = owner;
  s->fd = fd;
  s->collecting = 1;
  s->ping = s->pong = io_tick();
  ar_clients[ar_count++] = s;
  pthread_cond_signal(&ar_wake);
  pthread_mutex_unlock(&ar_mutex);
  return s;
failed:
  close(s->wake[0]); close(s->wake[1]); free(s);
  return NULL;
}

static void ar_leave(ArClient *s) {
  pthread_mutex_lock(&ar_mutex);
  for (size_t i = 0; i < ar_count; i++) {
    if (ar_clients[i] == s) { ar_clients[i] = ar_clients[--ar_count]; break; }
  }
  pthread_mutex_unlock(&ar_mutex);
  close(s->wake[0]); close(s->wake[1]); free(s);
}

static int ar_send(int fd, const void *bytes, size_t length) {
  ssize_t n;
  do n = send(fd, bytes, length, MSG_DONTWAIT); while (n < 0 && errno == EINTR);
  return n >= 0 && (size_t)n == length;
}

static size_t ar_header(unsigned char head[10], int opcode, size_t len) {
  head[0] = 0x80 | opcode;
  size_t size = 2;
  if (len < 126) head[1] = (unsigned char)len;
  else if (len <= 65535) {
    head[1] = 126; head[2] = (unsigned char)(len >> 8); head[3] = (unsigned char)len; size = 4;
  } else {
    head[1] = 127; size = 10;
    for (unsigned i = 0; i < 8; i++) head[9-i] = (unsigned char)((uint64_t)len >> (8*i));
  }
  return size;
}

static int ar_frame(int fd, int opcode, const void *data, size_t len) {
  unsigned char head[10];
  size_t size = ar_header(head, opcode, len);
  return ar_send(fd, head, size) && (!len || ar_send(fd, data, len));
}

static void ar_close(int fd, unsigned code) {
  unsigned char data[2] = {(unsigned char)(code >> 8), (unsigned char)code};
  ar_frame(fd, 8, data, sizeof(data));
}

static int ar_controls(ArClient *s) {
  for (int frame = 0; frame < 8; frame++) {
    ssize_t n = recv(s->fd, s->control + s->used, sizeof(s->control)-s->used, MSG_DONTWAIT);
    if (!n) return 0;
    if (n < 0 && errno != EAGAIN && errno != EWOULDBLOCK && errno != EINTR) return 0;
    if (n > 0) s->used += (size_t)n;
    if (s->used < 2) return 1;
    unsigned char *p = s->control;
    unsigned opcode = p[0] & 15, len = p[1] & 127;
    if ((p[0] & 0xf0) != 0x80 || !(p[1] & 128) || len > 125 ||
        (opcode != 8 && opcode != 9 && opcode != 10) || (opcode == 8 && len == 1)) {
      ar_close(s->fd, 1002); return 0;
    }
    if (s->used < 6 + len) return 1;
    for (unsigned i = 0; i < len; i++) p[6+i] ^= p[2+i%4];
    if (opcode == 8) { ar_close(s->fd, 1000); return 0; }
    if (opcode == 9 && !ar_frame(s->fd, 10, p+6, len)) return 0;
    if (opcode == 10) s->pong = io_tick();
    s->used -= 6 + len;
    memmove(p, p+6+len, s->used);
  }
  return 1;
}

static Term ar_answer(Env e, int fd, int next) {
  return io_tup(e, io_hand(fd), (Term)next);
}

static Term ar_next(Env e, IoWork *w) {
  ArClient *s = (ArClient *)w->data;
  int fd = s->fd;
  uint64_t now = io_tick();
  if (!ar_controls(s) || now - s->pong > 90000000000ull) goto done;
  if (now - s->ping > 20000000000ull) {
    if (!ar_frame(fd, 9, NULL, 0)) goto done;
    s->ping = now;
  }
  pthread_mutex_lock(&ar_mutex);
  if (s->dirty) {
    char buf[32];
    while (read(s->wake[0], buf, sizeof(buf)) > 0) {}
    s->dirty = 0; s->collecting = 1; s->nreads = 0; s->wildcard = 0;
    pthread_mutex_unlock(&ar_mutex);
    return ar_answer(e, fd, 1);
  }
  pthread_mutex_unlock(&ar_mutex);
  // A notification wakes this fiber immediately. The timer services WebSocket control frames.
  return io_wait_on(w, s->wake[0], POLLIN, now + 1000000000ull, ar_next);
done:
  ar_leave(s);
  return ar_answer(e, fd, 0);
}

typedef struct {
  ArClient *client;
  char *html;
  size_t len, offset, header_len;
  unsigned char header[10];
  uint64_t deadline;
} ArWrite;

// Stay on the IO reactor. A partial frame must drain before the next render starts.
static Term ar_writing(Env e, IoWork *w) {
  ArWrite *out = (ArWrite *)w->data;
  ArClient *s = out->client;
  int fd = s->fd, ok = 1;
  while (out->offset < out->header_len + out->len) {
    if (io_tick() >= out->deadline) { ok = 0; break; }
    int header = out->offset < out->header_len;
    size_t offset = header ? out->offset : out->offset - out->header_len;
    const void *data = header ? (void *)(out->header + offset) : (void *)(out->html + offset);
    size_t len = (header ? out->header_len : out->len) - offset;
    ssize_t n = send(fd, data, len, MSG_DONTWAIT);
    if (n > 0) { out->offset += (size_t)n; continue; }
    if (n < 0 && errno == EINTR) continue;
    if (n < 0 && (errno == EWOULDBLOCK || errno == EAGAIN))
      return io_wait_on(w, fd, POLLOUT, out->deadline, ar_writing);
    ok = 0; break;
  }
  free(out->html); free(out);
  if (!ok) { ar_leave(s); return ar_answer(e, fd, 0); }
  w->data = (char *)s;
  return ar_next(e, w);
}

// RFC 6455 uses SHA-1 only for the public opening challenge.
static int ar_handshake(char response[1400], const char *key, const char *protocol, char *origins) {
  char *host = strchr(origins, '\n');
  if (!host) return 0;
  *host++ = 0;
  const char *public_origin = getenv("BWF_PUBLIC_ORIGIN");
  if (public_origin ? strcmp(origins, public_origin) != 0 :
      (strncmp(origins, "http://", 7) || strcasecmp(origins+7, host))) return 0;
  if (strlen(key) != 24 || strcmp(key+22, "==") ||
      strspn(key, "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/") != 22 ||
      strlen(protocol) > 1024 || strspn(protocol, "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._%~-") != strlen(protocol)) return 0;
  static void *crypto;
  static unsigned char *(*sha1)(const unsigned char *, size_t, unsigned char *);
  static int (*base64)(unsigned char *, const unsigned char *, int);
  if (!crypto) {
    const char *paths[] = {getenv("BWF_LIBCRYPTO"), "/opt/homebrew/opt/openssl@3/lib/libcrypto.dylib", "libcrypto.3.dylib", "libcrypto.so.3"};
    for (unsigned i = 0; i < 4 && !crypto; i++) if (paths[i]) crypto = dlopen(paths[i], RTLD_NOW | RTLD_LOCAL);
    if (crypto) {
      *(void **)(&sha1) = dlsym(crypto, "SHA1");
      *(void **)(&base64) = dlsym(crypto, "EVP_EncodeBlock");
    }
  }
  if (!sha1 || !base64) return 0;
  char challenge[64], accept[32];
  unsigned char digest[20];
  snprintf(challenge, sizeof(challenge), "%s258EAFA5-E914-47DA-95CA-C5AB0DC85B11", key);
  sha1((unsigned char *)challenge, strlen(challenge), digest);
  base64((unsigned char *)accept, digest, sizeof(digest));
  int n = snprintf(response, 1400,
      "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: %s\r\nSec-WebSocket-Protocol: %s\r\n\r\n", accept, protocol);
  return n > 0 && n < 1400 ? n : 0;
}

Term exchange_run(Env e, Term *f, IoWork *w) {
  int fd = (int)io_hand_v(f[0]);
  unsigned op = (unsigned)f[1];
  uint64_t len[4];
  char *args[4];
  for (int i = 0; i < 4; i++) args[i] = io_cstr(e, f[2+i], &len[i]);
  Term answer;
  if (op == 0) {
    char response[1400];
    int n = ar_handshake(response, args[0], args[1], args[3]);
    ArClient *s = n ? ar_join(w, fd, args[2]) : NULL;
    if (!s) {
      const char *err = !n ? "HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\n\r\n" : "HTTP/1.1 503 Service Unavailable\r\nContent-Length: 0\r\n\r\n";
      ar_send(fd, err, strlen(err));
      answer = ar_answer(e, fd, 0);
    } else if (!ar_send(fd, response, (size_t)n)) {
      ar_leave(s);
      answer = ar_answer(e, fd, 0);
    } else answer = ar_answer(e, fd, 1);
  } else {
    pthread_mutex_lock(&ar_mutex);
    ArClient *s = ar_find(w);
    if (s) s->collecting = 0;
    pthread_mutex_unlock(&ar_mutex);
    if (!s) {
      const char err[] = "HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\n\r\n";
      ar_send(fd, err, sizeof(err)-1);
      answer = ar_answer(e, fd, 0);
    } else if (op != 1 || len[0] != 64) {
      ar_close(fd, op == 1 ? 1011 : op);
      ar_leave(s);
      answer = ar_answer(e, fd, 0);
    } else {
      int changed = strcmp(args[0], s->previous[0] ? s->previous : args[2]) != 0;
      memcpy(s->previous, args[0], 65);
      if (changed) {
        ArWrite *out = io_mem(calloc(1, sizeof(*out)));
        out->html = args[1]; args[1] = NULL;
        out->len = len[1]; out->client = s;
        w->data = (char *)out;
        out->header_len = ar_header(out->header, 1, out->len);
        out->deadline = io_tick() + 5000000000ull;
        answer = ar_writing(e, w);
      } else {
        w->data = (char *)s;
        answer = ar_next(e, w);
      }
    }
  }
  for (int i = 0; i < 4; i++) free(args[i]);
  return answer;
}

static void __attribute__((constructor)) exchange_use(void) {
  bwf_observe_read = ar_observe;
  io_eff(CID_EXCHANGE, exchange_run, 0);
}
