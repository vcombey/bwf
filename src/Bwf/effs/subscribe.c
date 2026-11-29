// One LISTEN connection per server. Subscriber sockets never block the listener.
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

enum { AR_LIMIT = 256 };
static pthread_mutex_t ar_mutex = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t ar_wake = PTHREAD_COND_INITIALIZER;
static int ar_clients[AR_LIMIT], ar_count, ar_ready;
static char *ar_database;
static const char ar_sync[] = "event: sync\ndata: {}\n\n";

static int ar_write(int fd, const char *message) {
  size_t len = strlen(message);
  int flags = MSG_DONTWAIT;
#ifdef MSG_NOSIGNAL
  flags |= MSG_NOSIGNAL;
#endif
  return send(fd, message, len, flags) == (ssize_t)len;
}

// Caller holds the mutex. A slow client reconnects and revalidates its current views.
static void ar_fanout(const char *message) {
  for (int i = 0; i < ar_count;) {
    if (ar_write(ar_clients[i], message)) ++i;
    else {
      close(ar_clients[i]);
      ar_clients[i] = ar_clients[--ar_count];
    }
  }
}

static int ar_topic(const char *s) {
  if (!s || !*s || strlen(s) > 63) return 0;
  return strspn(s, "abcdefghijklmnopqrstuvwxyz0123456789_-") == strlen(s);
}

static void ar_listen(ArConnection *conn) {
  ArResult *result = ar_pg.exec(conn, "LISTEN bwf_auto_refresh");
  int listening = result && ar_pg.result_status(result) == 1;
  if (result) ar_pg.clear(result);
  if (!listening) return;
  pthread_mutex_lock(&ar_mutex);
  ar_ready = 1;
  ar_fanout(ar_sync);
  pthread_mutex_unlock(&ar_mutex);
  struct pollfd pg = {.fd = ar_pg.socket(conn), .events = POLLIN};
  time_t heartbeat = time(NULL);
  for (;;) {
    int n = poll(&pg, 1, 10000);
    if (n < 0 && errno == EINTR) continue;
    if (n < 0 || (pg.revents & (POLLHUP | POLLERR | POLLNVAL))) break;
    if (n && !ar_pg.consume(conn)) break;
    pthread_mutex_lock(&ar_mutex);
    ArNotify *notice;
    while ((notice = ar_pg.next(conn))) {
      if (ar_topic(notice->payload)) {
        char event[96];
        snprintf(event, sizeof(event), "event: change\ndata: %s\n\n", notice->payload);
        ar_fanout(event);
      }
      ar_pg.release(notice);
    }
    if (time(NULL) - heartbeat >= 10) {
      ar_fanout(": keepalive\n\n");
      heartbeat = time(NULL);
    }
    int active = ar_count;
    pthread_mutex_unlock(&ar_mutex);
    if (!active) break;
  }
}

static void *ar_worker(void *arg) {
  const char *keys[] = {"dbname", "connect_timeout", NULL};
  const char *values[] = {arg, "5", NULL};
  for (;;) {
    pthread_mutex_lock(&ar_mutex);
    ar_ready = 0;
    while (!ar_count) pthread_cond_wait(&ar_wake, &ar_mutex);
    pthread_mutex_unlock(&ar_mutex);
    ArConnection *conn = ar_pg.connect(keys, values, 1);
    if (conn && ar_pg.status(conn) == 0) ar_listen(conn);
    if (conn) ar_pg.finish(conn);
    pthread_mutex_lock(&ar_mutex);
    ar_ready = 0;
    ar_fanout(": reconnecting\n\n");
    pthread_mutex_unlock(&ar_mutex);
    sleep(1);
  }
  return NULL;
}

Term subscribe_run(Env e, Term *f, IoWork *w) {
  (void)w;
  int fd = (int)io_hand_v(f[0]);
  uint64_t len;
  char *database = io_cstr(e, f[1], &len);
  pthread_mutex_lock(&ar_mutex);
#ifdef SO_NOSIGPIPE
  int one = 1;
  setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
#endif
  pthread_once(&ar_pg_once, ar_load);
  if (!ar_database && !io_nul(database, len) && ar_loaded) {
    pthread_t thread;
    if (!pthread_create(&thread, NULL, ar_worker, database)) {
      pthread_detach(thread);
      ar_database = database;
    }
  }
  int copy = -1;
  if (ar_database && !strcmp(ar_database, database) && ar_count < AR_LIMIT)
    copy = fcntl(fd, F_DUPFD_CLOEXEC, 0);
  if (copy < 0) {
    ar_write(fd, "HTTP/1.1 503 Service Unavailable\r\nRetry-After: 3\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
  } else if (ar_write(fd, "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nCache-Control: no-store\r\nX-Accel-Buffering: no\r\nX-Content-Type-Options: nosniff\r\nConnection: close\r\n\r\nretry: 1500\n\n") &&
             (!ar_ready || ar_write(fd, ar_sync))) {
    ar_clients[ar_count++] = copy;
    pthread_cond_signal(&ar_wake);
  } else close(copy);
  if (database != ar_database) free(database);
  pthread_mutex_unlock(&ar_mutex);
  return f[0];
}

static void __attribute__((constructor)) subscribe_use(void) { io_eff(CID_SUBSCRIBE, subscribe_run, 0); }
