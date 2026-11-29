// Host the framework's C effects inside the Bend JavaScript runtime.
// Only the Bun thread touches JS values. Workers see the same owned C buffers
// as in native Bend and wake its select loop through a pipe.
#include <node_api.h>
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <poll.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdatomic.h>
#include <stdint.h>
#include <sys/socket.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

static void check(napi_status status) {
  if (status != napi_ok) napi_fatal_error("Bwf", NAPI_AUTO_LENGTH, "Invalid internal effect ABI", NAPI_AUTO_LENGTH);
}

static void* io_mem(void* p) {
  if (!p) abort();
  return p;
}

typedef uint64_t Term;
typedef struct {
  napi_env js;
  napi_value* refs;
  size_t count, capacity;
} Frame, *Env;

// U32s occupy the low range. Other values refer to the current N-API
// callback's handle scope and never cross a thread or an asynchronous wait.
#define REF (UINT64_C(1) << 32)
static Term reference(Env e, napi_value value) {
  if (e->count == e->capacity) {
    e->capacity = e->capacity ? e->capacity * 2 : 64;
    e->refs = io_mem(realloc(e->refs, e->capacity * sizeof(*e->refs)));
  }
  e->refs[e->count] = value;
  return REF + e->count++;
}
static napi_value js_value(Env e, Term t) {
  if (t >= REF) return e->refs[t - REF];
  napi_value value;
  check(napi_create_uint32(e->js, t, &value));
  return value;
}
static Term from_js(Env e, napi_value value) {
  napi_valuetype type;
  check(napi_typeof(e->js, value, &type));
  if (type == napi_number) {
    uint32_t n;
    check(napi_get_value_uint32(e->js, value, &n));
    return n;
  }
  if (type == napi_boolean) {
    bool b;
    check(napi_get_value_bool(e->js, value, &b));
    return b;
  }
  return reference(e, value);
}
static napi_value property(Env e, napi_value obj, const char* name) {
  napi_value result;
  check(napi_get_named_property(e->js, obj, name, &result));
  return result;
}
static Term io_str(Env e, const char* s, size_t n) {
  napi_value value;
  check(napi_create_string_utf8(e->js, s, n, &value));
  return reference(e, value);
}
static char* io_cstr(Env e, Term t, uint64_t* length) {
  napi_value v = js_value(e, t);
  size_t n;
  check(napi_get_value_string_utf8(e->js, v, NULL, 0, &n));
  char* s = io_mem(malloc(n + 1));
  check(napi_get_value_string_utf8(e->js, v, s, n + 1, &n));
  *length = n;
  return s;
}
#define io_nul(s,n) (memchr(s, 0, n) != NULL)
#define io_hand(n) ((Term)(n))
#define io_hand_v(t) ((int)(t))

enum {CID_NIL, CID_CON, CID_NONE, CID_SOME, TAG_TUPLE, TAG_DONE, TAG_FAIL, TAG_REQUEST, TAG_COLUMN};
static const struct {
  const char* name;
  const char* fields[8];
} shapes[] = {
  {"Nil",{}}, {"Con",{"head","tail"}}, {"None",{}}, {"Some",{"value"}},
  {"Tuple",{"fst","snd"}}, {"Done",{"value"}}, {"Fail",{"error"}},
  {"NativeRequest",{"sql","params","checked","parameter_oids","columns","cardinality","parameter_types","reads"}},
  {"NativeColumn",{"name","oid","nullable","is_array","type_name"}}
};
static unsigned tag(Env e, Term t) {
  char name[64];
  size_t n;
  check(napi_get_value_string_utf8(e->js, property(e, js_value(e,t), "$"), name, sizeof(name), &n));
  for (unsigned i = 0; i < sizeof(shapes)/sizeof(*shapes); i++)
    if (!strcmp(name, shapes[i].name)) return i;
  napi_fatal_error("Bwf", NAPI_AUTO_LENGTH, "Unknown Bend constructor at effect boundary", NAPI_AUTO_LENGTH);
}
static Term construct(Env e, unsigned id, unsigned count, Term* fields) {
  napi_value obj;
  check(napi_create_object(e->js, &obj));
  const char* name = shapes[id].name;
  check(napi_set_named_property(e->js, obj, "$", js_value(e, io_str(e,name,strlen(name)))));
  for (unsigned i=0; i<count; i++)
    check(napi_set_named_property(e->js, obj, shapes[id].fields[i], js_value(e,fields[i])));
  return reference(e,obj);
}
static void unpack(Env e, Term t, unsigned count, Term* out) {
  unsigned id = tag(e,t);
  for (unsigned i=0; i<count; i++)
    out[i] = from_js(e,property(e,js_value(e,t),shapes[id].fields[i]));
}
#define term_aux(t) tag(e,t)
#define term_pak(id,unused) construct(e,id,0,NULL)
#define ctr_take(e,t,n,out) unpack(e,t,n,out)
#define spare_free(e,cls,action) action
#define io_box(e,id,a) construct(e,id,1,(Term[]){a})
#define io_node(e,id,a,b) construct(e,id,2,(Term[]){a,b})
#define io_tup(e,a,b) io_node(e,TAG_TUPLE,a,b)
#define io_done(e,v) io_box(e,TAG_DONE,v)
static Term io_fail(Env e, unsigned code, const char* message) {
  Term msg = io_str(e,message,strlen(message));
  return io_box(e,TAG_FAIL,io_tup(e,code,msg));
}

typedef struct IoWork IoWork;
typedef Term (*Resume)(Env,IoWork*);
struct IoWork {
  char* data;
  size_t size;
  unsigned code, hand, word, made;
  int pipefd[2], wait_fd, wait_out;
  uint64_t owner;
  pthread_t thread;
  void (*work)(IoWork*);
  Resume resume, pack;
  uint64_t deadline;
};
static uint64_t io_tick(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC,&ts);
  return (uint64_t)ts.tv_sec * 1000000000 + ts.tv_nsec;
}
#define PENDING UINT64_MAX
static void* worker(void* data) {
  IoWork* w = data;
  w->work(w);
  // EOF wakes select even if the scheduler starts polling after completion.
  close(w->pipefd[1]);
  return NULL;
}
// Match Bend's maximum of 64 blocking I/O workers. A saturated effect
// parks with its arguments already unpacked and keeps the scheduler available.
static atomic_uint active_workers;
static Term dispatch(Env unused, IoWork* w) {
  (void)unused;
  if (atomic_fetch_add(&active_workers,1) >= 64) {
    atomic_fetch_sub(&active_workers,1);
    w->pipefd[0] = -1;
    w->deadline = io_tick() + 1000000;
    w->resume = dispatch;
    return PENDING;
  }
  w->resume = w->pack;
  if (pipe(w->pipefd) == 0) {
    fcntl(w->pipefd[0],F_SETFD,FD_CLOEXEC);
    fcntl(w->pipefd[1],F_SETFD,FD_CLOEXEC);
    if (pthread_create(&w->thread,NULL,worker,w) == 0) return PENDING;
    close(w->pipefd[0]);
    close(w->pipefd[1]);
  }
  // A resource-starved host can still complete and release the reserved lease.
  w->pipefd[0] = -1;
  w->deadline = io_tick();
  atomic_fetch_sub(&active_workers,1);
  w->work(w);
  return PENDING;
}
static Term io_work(IoWork* w, void (*call)(IoWork*), Resume pack) {
  w->work = call;
  w->pack = pack;
  return dispatch(NULL,w);
}
static Term io_wait_on(IoWork* w,int fd,short events,uint64_t deadline,Resume resume) {
  w->wait_fd = fd;
  w->wait_out = (events & POLLOUT) != 0;
  w->deadline = deadline;
  w->resume = resume;
  return PENDING;
}
static int io_sys_addr(const char* host, unsigned port, struct sockaddr_in* at) {
  memset(at,0,sizeof(*at));
  at->sin_family = AF_INET;
  at->sin_port = htons(port);
  // Some inet_pton implementations accept zero-padded octets.
  for (const char* p=host; *p; p++)
    if ((p==host || p[-1]=='.') && *p=='0' && p[1]>='0' && p[1]<='9') return -1;
  return port <= 65535 && inet_pton(AF_INET,host,&at->sin_addr) == 1 ? 0 : -1;
}

// In the JS host, each foreign .js file registers its own effect with Bend.
#define CID_UNIT 1
#define io_eff(...) ((void)0)
#include "../../libs/http/effs/listen.c"
#include "../../libs/http/effs/receive.c"
#include "../../libs/http/effs/send_asset.c"
#include "../../libs/postgres_runtime/effs/transaction.c"
#include "../../src/Bwf/effs/crypto.c"
#include "../../src/Bwf/effs/tracking.c"
#define ar_owner(w) ((w)->owner)
#include "../../src/Bwf/effs/exchange.c"

static Term refresh_spawn(Env e, Term* f, IoWork* w) {
  (void)e;
  (void)f;
  ar_observe(w, "*");
  return 0;
}

static napi_value resume(napi_env js,napi_callback_info info);
static napi_value result(Env e, IoWork* w, Term term) {
  napi_value value;
  if (term != PENDING) {
    value = js_value(e,term);
    free(w);
  } else {
    napi_value next, fd, out, delay;
    check(napi_create_object(e->js,&value));
    check(napi_wrap(e->js,value,w,NULL,NULL,NULL));
    check(napi_create_function(e->js,"resume",NAPI_AUTO_LENGTH,resume,NULL,&next));
    check(napi_set_named_property(e->js,value,"resume",next));
    int descriptor = w->pipefd[0] >= 0 ? w->pipefd[0] : w->wait_fd;
    if (descriptor >= 0) {
      check(napi_create_int32(e->js,descriptor,&fd));
      check(napi_set_named_property(e->js,value,"fd",fd));
      check(napi_get_boolean(e->js,w->pipefd[0] < 0 && w->wait_out,&out));
      check(napi_set_named_property(e->js,value,"out",out));
    }
    if (w->pipefd[0] < 0) {
      uint64_t now = io_tick();
      double ms = w->deadline > now ? (w->deadline-now)/1e6 : 0;
      check(napi_create_double(e->js,ms,&delay));
      check(napi_set_named_property(e->js,value,"delay",delay));
    }
  }
  free(e->refs);
  return value;
}
static napi_value resume(napi_env js,napi_callback_info info) {
  void* context;
  napi_value pending;
  check(napi_get_cb_info(js,info,NULL,NULL,&pending,NULL));
  if (napi_remove_wrap(js,pending,&context) != napi_ok) {
    napi_throw_error(js,NULL,"Effect already resumed");
    return NULL;
  }
  IoWork* w = context;
  if (w->pipefd[0] >= 0) {
    pthread_join(w->thread,NULL);
    atomic_fetch_sub(&active_workers,1);
    close(w->pipefd[0]);
    w->pipefd[0] = -1;
  }
  w->wait_fd = -1;
  Frame e = {.js=js};
  return result(&e,w,w->resume(&e,w));
}
typedef Term (*Effect)(Env,Term*,IoWork*);
static const struct {const char* name; unsigned arity; Effect run;} effects[] = {
  {"listen",2,listen_run}, {"receive",3,receive_run}, {"send_asset",3,send_asset_run},
  {"pool_native",5,pool_native_run}, {"crypto",3,crypto_run},
  {"tracking",1,tracking_run}, {"exchange",6,exchange_run}, {"refresh_spawn",0,refresh_spawn}
};
static napi_value start(napi_env js,napi_callback_info info) {
  napi_value args[7];
  size_t count=7;
  void* context;
  check(napi_get_cb_info(js,info,&count,args,NULL,&context));
  size_t i = (size_t)context;
  if (count != effects[i].arity + 1) {
    napi_throw_type_error(js,NULL,"Incorrect Bend effect arity");
    return NULL;
  }
  Frame e = {.js=js};
  Term fields[6];
  for (size_t j=1; j<count; j++) fields[j-1]=from_js(&e,args[j]);
  int64_t owner;
  check(napi_get_value_int64(js,args[0],&owner));
  IoWork* w = io_mem(calloc(1,sizeof(*w)));
  w->pipefd[0] = w->wait_fd = -1;
  w->owner = (uint64_t)owner;
  return result(&e,w,effects[i].run(&e,fields,w));
}
NAPI_MODULE_INIT() {
  for (size_t i=0; i<sizeof(effects)/sizeof(*effects); i++) {
    napi_value func;
    check(napi_create_function(env,effects[i].name,NAPI_AUTO_LENGTH,start,(void*)i,&func));
    check(napi_set_named_property(env,exports,effects[i].name,func));
  }
  return exports;
}
