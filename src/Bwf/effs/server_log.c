#include <time.h>

#ifndef bwf_log_owner
#define bwf_log_owner(w) ((uintptr_t)(w))
#endif

// The scheduler calls synchronous effects on its event-loop thread. A bucket
// holds only active requests and is released on either outcome of TCP.send.
typedef struct BwfRequestLog {
  struct BwfRequestLog *next;
  uint64_t owner, started;
  char id[80];
  const char *method;
  char *route;
} BwfRequestLog;
enum { BWF_LOG_LISTEN, BWF_LOG_BEGIN, BWF_LOG_ROUTE, BWF_LOG_ERROR, BWF_LOG_COMPLETE, BWF_LOG_INTERRUPT };
static const char *const bwf_log_events[] = {
  "server.listening", NULL, NULL, "server.error", "http.request.completed", "http.request.interrupted"
};
static BwfRequestLog *bwf_log_requests[257];
static uint64_t bwf_log_sequence;

static const char *bwf_log_method(const char *method) {
  static const char *const known[] = {"GET", "HEAD", "POST", "PUT", "DELETE", "CONNECT", "OPTIONS", "TRACE", "PATCH", "QUERY"};
  for (size_t i = 0; i < sizeof(known)/sizeof(*known); ++i)
    if (!strcmp(method, known[i])) return known[i];
  return *method ? "_OTHER" : NULL;
}

static Term server_log_run(Env e, Term *fields, IoWork *w) {
  unsigned op = fields[0], number = fields[1];
  if (op > BWF_LOG_INTERRUPT) return 0;
  uint64_t owner = bwf_log_owner(w), length;
  BwfRequestLog **slot = &bwf_log_requests[owner % 257];
  while (*slot && (*slot)->owner != owner) slot = &(*slot)->next;
  BwfRequestLog *request = *slot;
  char *value = io_cstr(e, fields[2], &length);
  struct timespec now;
  clock_gettime(CLOCK_REALTIME, &now);
  if (op == BWF_LOG_BEGIN) {
    request = io_mem(calloc(1, sizeof(*request)));
    request->owner = owner;
    request->started = io_tick();
    request->method = bwf_log_method(value);
    snprintf(request->id, sizeof(request->id), "%llx-%lx-%lx-%llx",
             (unsigned long long)now.tv_sec, (unsigned long)now.tv_nsec, (unsigned long)getpid(),
             (unsigned long long)++bwf_log_sequence);
    *slot = request;
  } else if (op == BWF_LOG_ROUTE) {
    // An in-process MCP dispatch can select another route on the same worker.
    if (request && !request->route) { request->route = value; value = NULL; }
  } else {
    char date[32];
    struct tm utc;
    gmtime_r(&now.tv_sec, &utc);
    strftime(date, sizeof(date), "%Y-%m-%dT%H:%M:%S", &utc);
    const char *event = bwf_log_events[op];
    const char *severity = op == BWF_LOG_ERROR || op == BWF_LOG_INTERRUPT || (op == BWF_LOG_COMPLETE && number >= 500) ? "ERROR" : "INFO";
    flockfile(stdout);
    fprintf(stdout, "{\"timestamp\":\"%s.%03ldZ\",\"severity_text\":\"%s\",\"event_name\":\"%s\"",
            date, now.tv_nsec / 1000000, severity, event);
    if (request) {
      fprintf(stdout, ",\"request_id\":\"%s\"", request->id);
      if (request->method) fprintf(stdout, ",\"http.request.method\":\"%s\"", request->method);
      if (request->route) fprintf(stdout, ",\"http.route\":%s", request->route);
    }
    if (op == BWF_LOG_LISTEN) fprintf(stdout, ",\"server.port\":%u", number);
    if (op == BWF_LOG_ERROR) fprintf(stdout, ",\"error.type\":%s", value);
    if (op == BWF_LOG_COMPLETE) fprintf(stdout, ",\"http.response.status_code\":%u", number);
    if (op == BWF_LOG_INTERRUPT) fputs(",\"error.type\":\"http.send_failed\"", stdout);
    if (request && (op == BWF_LOG_COMPLETE || op == BWF_LOG_INTERRUPT)) {
      fprintf(stdout, ",\"duration_ms\":%llu", (unsigned long long)((io_tick() - request->started) / 1000000));
      *slot = request->next;
      free(request->route);
      free(request);
    }
    fputs("}\n", stdout);
    fflush(stdout);
    funlockfile(stdout);
  }
  free(value);
  return 0;
}

static void __attribute__((constructor)) server_log_use(void) {
#ifdef CID_UNIT
  io_eff(CID_SERVER_LOG, server_log_run, 0);
#else
  io_eff(CID(server_log), server_log_run);
#endif
}
