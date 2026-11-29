// PostgreSQL LISTEN wakes the affected Bend render activations. Only their owners write to sockets.
#include <dlfcn.h>
#include <poll.h>
#include <stdint.h>
#include <sys/random.h>
#include <pthread.h>
#include <time.h>
#ifdef __linux__
#include <sys/epoll.h>
#else
#include <sys/event.h>
#endif

typedef struct pg_conn ArConnection;
typedef struct pg_result ArResult;
typedef struct { char *channel; int pid; char *payload; } ArNotify;
static struct {
  ArConnection *(*connect)(const char *const *, const char *const *, int);
  int (*status)(const ArConnection *);
  ArResult *(*exec)(ArConnection *, const char *);
  ArResult *(*exec_params)(ArConnection *, const char *, int, const unsigned *, const char *const *, const int *, const int *, int);
  int (*result_status)(const ArResult *);
  int (*rows)(const ArResult *);
  char *(*value)(const ArResult *, int, int);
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
  AR_LOAD(exec_params, "PQexecParams"); AR_LOAD(rows, "PQntuples"); AR_LOAD(value, "PQgetvalue");
  AR_LOAD(finish, "PQfinish"); AR_LOAD(socket, "PQsocket"); AR_LOAD(consume, "PQconsumeInput");
  AR_LOAD(next, "PQnotifies"); AR_LOAD(release, "PQfreemem");
#undef AR_LOAD
  ar_loaded = 1;
}

#ifndef ar_owner
#define ar_owner(w) ((uintptr_t)(w))
#endif

enum { AR_LIMIT = 256, AR_SCOPES = 256, AR_TABLES = 64, AR_COMMAND = 8192, AR_CHANGES = 65536,
       AR_PENDING_BYTES = 16777216, AR_SNAPSHOTS = 1024 };

typedef struct {
  char tables[AR_TABLES][64];
  size_t count;
  int wildcard;
} ArReads;

typedef struct {
  char id[17], previous[65], token[65];
  char *descriptor; // mode, encoded target and local URL, separated by newlines
  ArReads reads;
  char *changes;
  size_t changes_len;
  int dirty, full;
} ArScope;

typedef struct {
  uint64_t owner, revision;
  char token[65];
  char *database;
  int tracking;
  ArReads reads;
} ArCapture;

typedef struct {
  uint64_t revision, expires;
  char token[65], owner[65], hash[65];
  char *request;
  ArReads reads;
} ArSnapshot;

typedef struct {
  uint64_t owner;
  int fd, wake[2], events;
  ArScope *scopes[AR_SCOPES], *rendering;
  ArReads observed;
  char session[65], *batch;
  int tracking, enrolled;
  size_t count, cursor, used, message_len;
  unsigned char input[AR_COMMAND+14];
  char message[AR_COMMAND+1];
  int fragmented;
  uint64_t ping, pong;
} ArClient;

static pthread_mutex_t ar_mutex = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t ar_wake = PTHREAD_COND_INITIALIZER;
static ArClient *ar_clients[AR_LIMIT];
static size_t ar_count;
static ArCapture ar_captures[AR_LIMIT];
static size_t ar_capture_count;
static ArSnapshot ar_snapshots[AR_SNAPSHOTS];
static size_t ar_snapshot_cursor;
static uint64_t ar_revision;
static size_t ar_pending_bytes;
static int ar_listening;
static char *ar_database;
static void (*bwf_observe_read)(IoWork *, const char *);

static ArClient *ar_find(IoWork *w) {
  uint64_t owner = ar_owner(w);
  if (!owner) return NULL;
  for (size_t i = 0; i < ar_count; i++)
    if (ar_clients[i]->owner == owner) return ar_clients[i];
  return NULL;
}

static int ar_reads(ArReads *reads, const char *name) {
  for (size_t i = 0; i < reads->count; i++)
    if (!strcmp(reads->tables[i], name)) return 1;
  return 0;
}

static ArCapture *ar_capture(uint64_t owner) {
  if (!owner) return NULL;
  for (size_t i = 0; i < ar_capture_count; i++)
    if (ar_captures[i].owner == owner) return &ar_captures[i];
  return NULL;
}

static void ar_observe(IoWork *owner, const char *name) {
  pthread_mutex_lock(&ar_mutex);
  ArClient *client = ar_find(owner);
  ArReads *reads = client && client->tracking ? &client->observed : NULL;
  if (!reads) {
    ArCapture *capture = ar_capture(ar_owner(owner));
    if (capture && capture->tracking) reads = &capture->reads;
  }
  if (reads && !reads->wildcard && !ar_reads(reads, name)) {
    if (!strcmp(name, "*") || strlen(name) >= sizeof(reads->tables[0]) || reads->count == AR_TABLES)
      reads->wildcard = 1;
    else strcpy(reads->tables[reads->count++], name);
  }
  pthread_mutex_unlock(&ar_mutex);
}

#if defined(CID_IO_spawn)
#define AR_SPAWN_EFFECT io_eff_rows[CID_IO_spawn]
#elif defined(CID_IO_SPAWN)
#define AR_SPAWN_EFFECT io_eff_rows[CID_IO_SPAWN].run
#endif

#ifdef AR_SPAWN_EFFECT
// A child activation can read tables after the parent yields. Keep a conservative
// subscription for renders that actually fork, without attributing other users' reads.
static Effect ar_original_spawn;
static Term ar_spawn(Env e, Term *f, IoWork *w) {
  ar_observe(w, "*");
  return ar_original_spawn(e, f, w);
}
#endif

static void ar_clear_changes(ArScope *scope) {
  free(scope->changes);
  ar_pending_bytes -= scope->changes_len;
  scope->changes = NULL;
  scope->changes_len = 0;
}

static void ar_full_refresh(ArScope *scope) {
  ar_clear_changes(scope);
  scope->full = 1;
}

static void ar_queue_change(ArScope *scope, const char *event) {
  if (scope->full) return;
  size_t len = event ? strlen(event) : 0;
  size_t needed = len + (scope->changes_len != 0);
  if (!len || scope->changes_len + needed > AR_CHANGES || ar_pending_bytes + needed > AR_PENDING_BYTES) {
    ar_full_refresh(scope);
    return;
  }
  char *changes = realloc(scope->changes, scope->changes_len + needed);
  if (!changes) { ar_full_refresh(scope); return; }
  scope->changes = changes;
  if (scope->changes_len) changes[scope->changes_len++] = ',';
  memcpy(changes + scope->changes_len, event, len);
  scope->changes_len += len;
  ar_pending_bytes += needed;
}

// Batch committed events per subscription. Changes during a render cannot be
// tested against dependencies that have yet to be discovered by that render.
static void ar_changed(const char *table, const char *event) {
  pthread_mutex_lock(&ar_mutex);
  ar_revision++;
  for (size_t i = 0; i < ar_count; i++) {
    ArClient *s = ar_clients[i];
    int changed = 0;
    for (size_t j = 0; j < s->count; j++) {
      ArScope *scope = s->scopes[j];
      if (!table || !strcmp(table, "bwf_sessions") || scope == s->rendering || scope->reads.wildcard || ar_reads(&scope->reads, table)) {
        ar_queue_change(scope, table && !strcmp(table, "bwf_sessions") ? NULL : event);
        changed = changed || !scope->dirty;
        scope->dirty = 1;
      }
    }
    if (changed) {
      char byte = 1;
      ssize_t n;
      do n = write(s->wake[1], &byte, 1); while (n < 0 && errno == EINTR);
    }
  }
  pthread_mutex_unlock(&ar_mutex);
}

static void ar_notification(ArConnection *conn, char *notice) {
  char *event = strchr(notice, '\n');
  if (event) *event++ = 0;
  const char *table = *notice ? notice : NULL;
  if (!event || *event != '@') {
    ar_changed(table, event && !strchr(event, '\n') ? event : NULL);
    return;
  }
  const char *id = event + 1;
  size_t length = strlen(id);
  if (!table || !length || length > 19 || strspn(id, "0123456789") != length) {
    ar_changed(table, NULL);
    return;
  }
  char limit[12];
  snprintf(limit, sizeof(limit), "%d", AR_CHANGES);
  const char *params[] = {id, table, limit};
  ArResult *payload = ar_pg.exec_params(conn,
    "SELECT payload::text FROM bwf_runtime.change_notifications "
    "WHERE id = $1::bigint AND payload->>'table' = $2 AND octet_length(payload::text) <= $3::int",
    3, NULL, params, NULL, NULL, 0);
  const char *row = payload && ar_pg.result_status(payload) == 2 && ar_pg.rows(payload) == 1 ? ar_pg.value(payload, 0, 0) : NULL;
  ar_changed(table, row);
  if (payload) ar_pg.clear(payload);
}

static void ar_listen(ArConnection *conn) {
  ArResult *result = ar_pg.exec(conn, "LISTEN bwf_table_changed");
  int listening = result && ar_pg.result_status(result) == 1;
  if (result) ar_pg.clear(result);
  if (!listening) return;
  ar_changed(NULL, NULL); // Close the gap before LISTEN became effective, including reconnects.
  pthread_mutex_lock(&ar_mutex);
  ar_listening = 1;
  pthread_mutex_unlock(&ar_mutex);
  struct pollfd pg = {.fd = ar_pg.socket(conn), .events = POLLIN};
  for (;;) {
    int n = poll(&pg, 1, 5000);
    if (n < 0 && errno == EINTR) continue;
    if (n < 0 || (pg.revents & (POLLHUP | POLLERR | POLLNVAL))) break;
    if (n && !ar_pg.consume(conn)) break;
    ArNotify *notice;
    while ((notice = ar_pg.next(conn))) {
      ar_notification(conn, notice->payload);
      ar_pg.release(notice);
    }
    pthread_mutex_lock(&ar_mutex);
    int active = ar_count != 0 || ar_capture_count != 0;
    pthread_mutex_unlock(&ar_mutex);
    if (!active) break;
  }
  pthread_mutex_lock(&ar_mutex);
  ar_listening = 0;
  pthread_mutex_unlock(&ar_mutex);
}

static void *ar_worker(void *database) {
  const char *keys[] = {"dbname", "connect_timeout", NULL};
  const char *values[] = {database, "5", NULL};
  for (;;) {
    pthread_mutex_lock(&ar_mutex);
    while (!ar_count && !ar_capture_count) pthread_cond_wait(&ar_wake, &ar_mutex);
    pthread_mutex_unlock(&ar_mutex);
    ArConnection *conn = ar_pg.connect(keys, values, 1);
    if (conn && ar_pg.status(conn) == 0) ar_listen(conn);
    if (conn) ar_pg.finish(conn);
    sleep(1);
  }
  return NULL;
}

// Bend parks on one descriptor. Combine browser commands and database wakeups so
// both are serviced immediately without a thread or polling timer per fragment.
static int ar_events(int socket, int wake) {
#ifdef __linux__
  int fd = epoll_create1(EPOLL_CLOEXEC);
  struct epoll_event ev = {.events = EPOLLIN};
  if (fd >= 0 && !epoll_ctl(fd, EPOLL_CTL_ADD, socket, &ev) &&
      !epoll_ctl(fd, EPOLL_CTL_ADD, wake, &ev)) return fd;
#else
  int fd = kqueue();
  struct kevent ev[2];
  EV_SET(ev, socket, EVFILT_READ, EV_ADD, 0, 0, NULL);
  EV_SET(ev+1, wake, EVFILT_READ, EV_ADD, 0, 0, NULL);
  if (fd >= 0 && fcntl(fd, F_SETFD, FD_CLOEXEC) == 0 &&
      kevent(fd, ev, 2, NULL, 0, NULL) == 0) return fd;
#endif
  if (fd >= 0) close(fd);
  return -1;
}

static void ar_remove(ArClient *s, size_t index) {
  free(s->scopes[index]->descriptor);
  ar_clear_changes(s->scopes[index]);
  free(s->scopes[index]);
  s->scopes[index] = s->scopes[--s->count];
}

// Caller holds ar_mutex. There is one listener per serving process.
static void ar_start_listener(const char *database) {
  if (!ar_database && ar_loaded) {
    pthread_t thread;
    char *copy = strdup(database);
    if (copy && !pthread_create(&thread, NULL, ar_worker, copy)) {
      ar_database = copy;
      pthread_detach(thread);
    } else free(copy);
  }
  pthread_cond_signal(&ar_wake);
}

static void ar_begin_capture(IoWork *w, const char *database) {
  uint64_t owner = ar_owner(w);
  pthread_once(&ar_pg_once, ar_load);
  pthread_mutex_lock(&ar_mutex);
  if (owner && ar_capture_count < AR_LIMIT) {
    ArCapture *capture = &ar_captures[ar_capture_count++];
    *capture = (ArCapture){.owner = owner};
    if (!ar_database) capture->database = strdup(database);
#ifdef AR_SPAWN_EFFECT
    if (!ar_original_spawn) { ar_original_spawn = AR_SPAWN_EFFECT; AR_SPAWN_EFFECT = ar_spawn; }
#endif
  }
  pthread_mutex_unlock(&ar_mutex);
}

// Called on the Bend scheduler thread. The listener only mutates pending changes.
static const char *ar_track(IoWork *w, unsigned op) {
  const char *answer = op == 0 ? "*" : "";
  pthread_mutex_lock(&ar_mutex);
  ArClient *s = ar_find(w);
  ArCapture *capture = ar_capture(ar_owner(w));
  if (s && s->rendering) {
    if (op == 0) { s->tracking = s->enrolled = 1; answer = s->batch; }
    if (op == 1) s->tracking = 0;
    if (op == 2 && s->enrolled) answer = s->rendering->token;
  } else if (capture) {
    if (op == 0) {
      if (capture->database) ar_start_listener(capture->database);
      else pthread_cond_signal(&ar_wake);
      unsigned char random[32];
      if (!capture->token[0] && !getentropy(random, sizeof(random))) {
        for (unsigned i = 0; i < sizeof(random); i++)
          snprintf(capture->token + i * 2, 3, "%02x", random[i]);
      }
      // A cold listener may become ready before the controller starts reading.
      if (!capture->tracking || !capture->revision)
        capture->revision = ar_listening ? ar_revision : 0;
      capture->tracking = 1;
      if (!ar_listening && ar_database) answer = "wait";
    }
    if (op == 1) capture->tracking = 0;
    if (op == 2) answer = capture->token;
  }
  pthread_mutex_unlock(&ar_mutex);
  return answer;
}

static void ar_save_capture(IoWork *w, const char *owner, const char *hash, const char *request) {
  pthread_mutex_lock(&ar_mutex);
  ArCapture *capture = ar_capture(ar_owner(w));
  if (capture) {
    if (*capture->token && strlen(owner) == 64 && strlen(hash) == 64 && *request) {
      ArSnapshot *saved = &ar_snapshots[ar_snapshot_cursor++ % AR_SNAPSHOTS];
      free(saved->request);
      saved->request = strdup(request);
      saved->revision = capture->revision;
      saved->expires = io_tick() + 300000000000ull;
      strcpy(saved->token, capture->token);
      strcpy(saved->owner, owner);
      strcpy(saved->hash, hash);
      saved->reads = capture->reads;
    }
    free(capture->database);
    *capture = ar_captures[--ar_capture_count];
  }
  pthread_mutex_unlock(&ar_mutex);
}

static ArClient *ar_join(IoWork *owner, int fd, const char *database, const char *session) {
  ArClient *s = calloc(1, sizeof(*s));
  if (!s || pipe(s->wake)) { free(s); return NULL; }
  s->events = ar_events(fd, s->wake[0]);
  if (s->events < 0) goto failed;
  for (int i = 0; i < 2; ++i) {
    if (fcntl(s->wake[i], F_SETFL, O_NONBLOCK) < 0 || fcntl(s->wake[i], F_SETFD, FD_CLOEXEC) < 0)
      goto failed;
  }
  pthread_once(&ar_pg_once, ar_load);
  pthread_mutex_lock(&ar_mutex);
  ar_start_listener(database);
  if (!ar_database || strcmp(ar_database, database) || ar_count == AR_LIMIT) {
    pthread_mutex_unlock(&ar_mutex);
    goto failed;
  }
#ifdef AR_SPAWN_EFFECT
  // Setup and dispatch both run on Bend's IO loop, after effect registration.
  if (!ar_original_spawn) {
    ar_original_spawn = AR_SPAWN_EFFECT;
    AR_SPAWN_EFFECT = ar_spawn;
  }
#endif
  s->owner = ar_owner(owner);
  strcpy(s->session, session);
  s->fd = fd;
  s->ping = s->pong = io_tick();
  ar_clients[ar_count++] = s;
  pthread_cond_signal(&ar_wake);
  pthread_mutex_unlock(&ar_mutex);
  return s;
failed:
  if (s->events >= 0) close(s->events);
  close(s->wake[0]); close(s->wake[1]); free(s);
  return NULL;
}

static void ar_leave(ArClient *s) {
  pthread_mutex_lock(&ar_mutex);
  for (size_t i = 0; i < ar_count; i++) {
    if (ar_clients[i] == s) { ar_clients[i] = ar_clients[--ar_count]; break; }
  }
  pthread_mutex_unlock(&ar_mutex);
  free(s->batch);
  while (s->count) ar_remove(s, s->count-1);
  close(s->events);
  close(s->wake[0]); close(s->wake[1]); free(s);
}

static ssize_t ar_send_bytes(int fd, const void *bytes, size_t length) {
#ifdef MSG_NOSIGNAL
  return send(fd, bytes, length, MSG_DONTWAIT | MSG_NOSIGNAL);
#else
  return send(fd, bytes, length, MSG_DONTWAIT);
#endif
}

static int ar_send(int fd, const void *bytes, size_t length) {
  ssize_t n;
  do n = ar_send_bytes(fd, bytes, length); while (n < 0 && errno == EINTR);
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

// The client can attach to a server-issued id or retire its local generation.
static int ar_command(ArClient *s, char *message) {
  int add = *message == '+';
  if (!add && *message != '-') return 1002;
  char *id = message + 1, *token = strchr(id, '\n'), *hash = NULL;
  if (add != (token != NULL)) return 1002;
  if (token) {
    *token++ = 0;
    hash = strchr(token, '\n');
    if (!hash) return 1002;
    *hash++ = 0;
    if (strlen(token) != 64 || strspn(token, "0123456789abcdef") != 64 ||
        (strcmp(hash, "-") && (strlen(hash) != 64 || strspn(hash, "0123456789abcdef") != 64))) return 1002;
  }
  size_t n = strlen(id);
  if (!n || n > 16 || strspn(id, "0123456789") != n) return 1002;
  int code = 0;
  pthread_mutex_lock(&ar_mutex);
  size_t i = 0;
  while (i < s->count && strcmp(s->scopes[i]->id, id)) i++;
  if (!add) {
    if (i < s->count) ar_remove(s, i);
  } else if (i < s->count || s->count == AR_SCOPES) {
    code = 1008;
  } else {
    ArSnapshot *saved = NULL;
    for (size_t j = 0; j < AR_SNAPSHOTS; j++) {
      ArSnapshot *candidate = &ar_snapshots[j];
      if (candidate->request && candidate->expires > io_tick() &&
          !strcmp(candidate->token, token) && !strcmp(candidate->owner, s->session)) {
        saved = candidate;
        break;
      }
    }
    ArScope *scope = calloc(1, sizeof(*scope));
    if (!scope || !(scope->descriptor = strdup(saved ? saved->request : ""))) {
      free(scope);
      code = 1011;
    } else {
      strcpy(scope->id, id);
      strcpy(scope->token, token);
      strcpy(scope->previous, hash);
      if (saved) scope->reads = saved->reads;
      scope->dirty = !saved || !ar_listening || !saved->revision || saved->revision != ar_revision || strcmp(hash, saved->hash);
      scope->full = scope->dirty;
      s->scopes[s->count++] = scope;
    }
  }
  pthread_mutex_unlock(&ar_mutex);
  return code;
}

static int ar_input(ArClient *s) {
  unsigned char *p = s->input;
  unsigned frames = 0;
  for (;;) {
    if (s->used >= 2) {
      unsigned op = p[0] & 15;
      int fin = p[0] & 128;
      size_t len = p[1] & 127, header = 2;
      if (p[0] & 112 || !(p[1] & 128) || (op != 0 && op != 1 && op != 8 && op != 9 && op != 10)) return 1002;
      if (op >= 8 && (!fin || len > 125 || (op == 8 && len == 1))) return 1002;
      if (len == 127) return 1009;
      if (len == 126 && s->used >= 4) {
        len = (size_t)p[2]*256 + p[3]; header = 4;
        if (len < 126) return 1002;
      }
      if (len > AR_COMMAND) return 1009;
      size_t total = header+4+len;
      if (s->used >= total) {
        unsigned char *body = p+header+4;
        for (size_t i = 0; i < len; i++) body[i] ^= p[header+i%4];
        if (op == 8) return 1000;
        if (op == 9 && !ar_frame(s->fd, 10, body, len)) return 1001;
        if (op == 10) s->pong = io_tick();
        if (op <= 1) {
          if ((op == 0) != s->fragmented) return 1002;
          if (len > AR_COMMAND-s->message_len) return 1009;
          for (size_t i = 0; i < len; i++)
            if (body[i] != '\n' && (body[i] < 33 || body[i] > 126)) return 1007;
          memcpy(s->message+s->message_len, body, len);
          s->message_len += len;
          s->fragmented = !fin;
          if (fin) {
            s->message[s->message_len] = 0;
            int code = ar_command(s, s->message);
            if (code) return code;
            s->message_len = 0;
          }
        }
        s->used -= total;
        memmove(p, p+total, s->used);
        if (++frames == 64) return -1; // Yield to other tabs, including with buffered input.
        continue;
      }
    }
    ssize_t n = recv(s->fd, p+s->used, sizeof(s->input)-s->used, MSG_DONTWAIT);
    if (n > 0) { s->used += (size_t)n; continue; }
    if (n < 0 && errno == EINTR) continue;
    return n < 0 && (errno == EAGAIN || errno == EWOULDBLOCK) ? 0 : 1001;
  }
}

static Term ar_answer(Env e, int fd, const char *job) {
  return io_tup(e, io_hand(fd), io_str(e, job, strlen(job)));
}

static void ar_take_batch(ArClient *client, ArScope *scope) {
  free(client->batch);
  if (scope->full || !scope->changes_len) client->batch = io_mem(strdup("*"));
  else {
    client->batch = io_mem(malloc(scope->changes_len + 3));
    client->batch[0] = '[';
    memcpy(client->batch + 1, scope->changes, scope->changes_len);
    strcpy(client->batch + 1 + scope->changes_len, "]");
  }
  ar_clear_changes(scope);
  scope->dirty = scope->full = 0;
}

static Term ar_next(Env e, IoWork *w) {
  ArClient *s = (ArClient *)w->data;
  int fd = s->fd;
  // Consume the readiness events before draining the actual input descriptors.
#ifdef __linux__
  struct epoll_event events[2];
  epoll_wait(s->events, events, 2, 0);
#else
  struct kevent events[2];
  struct timespec zero = {0};
  kevent(s->events, NULL, 0, events, 2, &zero);
#endif
  int code = ar_input(s);
  uint64_t now = io_tick();
  if (code > 0) { ar_close(fd, code); goto done; }
  if (now - s->pong > 90000000000ull) goto done;
  if (now - s->ping >= 20000000000ull) {
    if (!ar_frame(fd, 9, NULL, 0)) goto done;
    s->ping = now;
  }
  pthread_mutex_lock(&ar_mutex);
  char buf[128];
  while (read(s->wake[0], buf, sizeof(buf)) > 0) {}
  for (size_t j = 0; j < s->count; j++) {
    size_t i = (s->cursor+j) % s->count;
    ArScope *scope = s->scopes[i];
    if (!scope->dirty) continue;
    ar_take_batch(s, scope);
    s->tracking = s->enrolled = 0;
    s->observed.count = s->observed.wildcard = 0;
    s->rendering = scope; s->cursor = i+1;
    pthread_mutex_unlock(&ar_mutex);
    return ar_answer(e, fd, *scope->descriptor ? scope->descriptor : "expired");
  }
  pthread_mutex_unlock(&ar_mutex);
  return io_wait_on(w, s->events, POLLIN, code < 0 ? now : s->ping + 20000000000ull, ar_next);
done:
  ar_leave(s);
  return ar_answer(e, fd, "");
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
    ssize_t n = ar_send_bytes(fd, data, len);
    if (n > 0) { out->offset += (size_t)n; continue; }
    if (n < 0 && errno == EINTR) continue;
    if (n < 0 && (errno == EWOULDBLOCK || errno == EAGAIN))
      return io_wait_on(w, fd, POLLOUT, out->deadline, ar_writing);
    ok = 0; break;
  }
  free(out->html); free(out);
  if (!ok) { ar_leave(s); return ar_answer(e, fd, ""); }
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
#if defined(SO_NOSIGPIPE)
  if (op == 0 || op == 403) {
    int one = 1;
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
  }
#endif
  uint64_t len[4];
  char *args[4];
  for (int i = 0; i < 4; i++) args[i] = io_cstr(e, f[2+i], &len[i]);
  Term answer;
  if (op == 3) {
    ar_begin_capture(w, args[0]);
    answer = ar_answer(e, fd, "");
  } else if (op == 4) {
    ar_save_capture(w, args[0], args[1], args[2]);
    answer = ar_answer(e, fd, "");
  } else if (op == 0) {
    char response[1400];
    char *session = strrchr(args[3], '\n');
    if (session) *session++ = 0;
    int n = session && strlen(session) == 64 ? ar_handshake(response, args[0], args[1], args[3]) : 0;
    ArClient *s = n ? ar_join(w, fd, args[2], session) : NULL;
    if (!s) {
      const char *err = !n ? "HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\n\r\n" : "HTTP/1.1 503 Service Unavailable\r\nContent-Length: 0\r\n\r\n";
      ar_send(fd, err, strlen(err));
      answer = ar_answer(e, fd, "");
    } else if (!ar_send(fd, response, (size_t)n)) {
      ar_leave(s);
      answer = ar_answer(e, fd, "");
    } else { w->data = (char *)s; answer = ar_next(e, w); }
  } else {
    pthread_mutex_lock(&ar_mutex);
    ArClient *s = ar_find(w);
    ArScope *scope = s ? s->rendering : NULL;
    if (s) s->rendering = NULL;
    if (scope && op == 1) scope->reads = s->observed;
    pthread_mutex_unlock(&ar_mutex);
    if (!s) {
      const char err[] = "HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\n\r\n";
      ar_send(fd, err, sizeof(err)-1);
      answer = ar_answer(e, fd, "");
    } else if (!scope) {
      ar_leave(s);
      answer = ar_answer(e, fd, "");
    } else if (op == 2) {
      w->data = (char *)s;
      answer = ar_next(e, w);
    } else {
      const char *status = op == 1 && len[0] == 64 ? args[0] :
                           op == 4410 ? "expired" : op == 4401 ? "auth" : op == 4404 ? "gone" : "retry";
      int html = status == args[0];
      if (!html || strcmp(scope->previous, status)) {
        ArWrite *out = io_mem(calloc(1, sizeof(*out)));
        size_t prefix = strlen(scope->id)+strlen(status)+2;
        out->len = prefix + (html ? len[1] : 0);
        out->html = io_mem(malloc(out->len+1));
        snprintf(out->html, prefix+1, "%s\n%s\n", scope->id, status);
        if (html) {
          memcpy(out->html+prefix, args[1], len[1]);
          strcpy(scope->previous, status);
        } else {
          pthread_mutex_lock(&ar_mutex);
          for (size_t i = 0; i < s->count; i++) {
            if (s->scopes[i] == scope) { ar_remove(s, i); break; }
          }
          pthread_mutex_unlock(&ar_mutex);
        }
        out->client = s;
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

static const char *(*bwf_track_scope)(IoWork *, unsigned);
static void __attribute__((constructor)) exchange_use(void) {
  bwf_observe_read = ar_observe;
  bwf_track_scope = ar_track;
#ifdef CID_UNIT
  io_eff(CID_EXCHANGE, exchange_run, 0);
#else
  io_eff(CID(exchange), exchange_run);
#endif
}
