#ifndef CID_UNIT
#define CID_CON CID(Con)
#define CID_NIL CID(Nil)
#define CID_SOME CID(Some)
#define CID_NONE CID(None)
#endif

#include <dlfcn.h>
#include <stdatomic.h>
#include <poll.h>
typedef struct pg_conn PGconn;
typedef struct pg_result PGresult;
typedef struct pg_cancel PGcancel;
typedef struct pg_cancel_conn PGcancelConn;
typedef struct {
  char* name;
  unsigned oid;
  int nullable, array, converted_count;
  char* type_name;
  char** converted;
} BwfColumn;
typedef struct {
  char* sql;
  int count;
  char** params;
  PGresult* result;
  int checked;
  unsigned cardinality;
  int parameter_count;
  unsigned* parameter_oids;
  char** parameter_types;
  int parameter_type_count;
  int column_count;
  BwfColumn* columns;
} BwfStatement;
typedef struct BwfPool BwfPool;
typedef struct BwfSlot BwfSlot;

typedef struct {
  char* database;
  size_t count;
  BwfStatement* statements;
  const char* error;
  unsigned operation, handle, option, savepoint;
  uint64_t deadline;
  BwfPool* pool;
  BwfSlot* slot;
} BwfBatch;
enum BwfOperation {
  BWF_OPEN, BWF_CLOSE, BWF_BEGIN, BWF_FINISH, BWF_EXECUTE, BWF_PIPELINE, BWF_CANCEL, BWF_BATCH,
  BWF_SAVEPOINT, BWF_END_SAVEPOINT, BWF_OPEN_APPLICATION, BWF_APPLICATION_BATCH, BWF_APPLICATION_BEGIN
};
enum { BWF_ERROR=1, BWF_BUSY };
enum { BWF_TX_IDLE=0, BWF_TX_INTRANS=2 };
enum { BWF_COMMAND_OK=1, BWF_TUPLES_OK, BWF_PIPELINE_SYNC=10 };
enum { BWF_MANY, BWF_OPTIONAL, BWF_ONE, BWF_AFFECTED };
static void* bwf_pq;
static PGconn* (*bwf_PQconnectdb)(const char*);
static int (*bwf_PQstatus)(const PGconn*);
static void (*bwf_PQfinish)(PGconn*);
static PGresult* (*bwf_PQexec)(PGconn*, const char*);
static PGresult* (*bwf_PQexecParams)(PGconn*,const char*,int,const unsigned*,const char* const*,const int*,const int*,int);
static int (*bwf_PQresultStatus)(const PGresult*);
static int (*bwf_PQntuples)(const PGresult*);
static int (*bwf_PQnfields)(const PGresult*);
static char* (*bwf_PQfname)(const PGresult*,int);
static unsigned (*bwf_PQftype)(const PGresult*,int);
static int (*bwf_PQgetisnull)(const PGresult*,int,int);
static char* (*bwf_PQgetvalue)(const PGresult*,int,int);
static char* (*bwf_PQcmdTuples)(PGresult*);
static int (*bwf_PQgetlength)(const PGresult*,int,int);
static void (*bwf_PQclear)(PGresult*);
static int (*bwf_PQtransactionStatus)(const PGconn*);
static char* (*bwf_PQresultErrorField)(const PGresult*, int);
static int (*bwf_PQsocket)(const PGconn*);
static int (*bwf_PQsetnonblocking)(PGconn*, int);
static int (*bwf_PQsendQueryParams)(PGconn*, const char*, int, const unsigned*, const char* const*, const int*, const int*, int);
static int (*bwf_PQsendPrepare)(PGconn*, const char*, const char*, int, const unsigned*);
static int (*bwf_PQsendQueryPrepared)(PGconn*, const char*, int, const char* const*, const int*, const int*, int);
static int (*bwf_PQflush)(PGconn*);
static int (*bwf_PQconsumeInput)(PGconn*);
static int (*bwf_PQisBusy)(PGconn*);
static PGresult* (*bwf_PQgetResult)(PGconn*);
static int (*bwf_PQenterPipelineMode)(PGconn*);
static int (*bwf_PQexitPipelineMode)(PGconn*);
static int (*bwf_PQsendPipelineSync)(PGconn*);
static int (*bwf_PQpipelineSync)(PGconn*);
static PGcancelConn* (*bwf_PQcancelCreate)(PGconn*);
static int (*bwf_PQcancelStart)(PGcancelConn*);
static int (*bwf_PQcancelPoll)(PGcancelConn*);
static int (*bwf_PQcancelSocket)(const PGcancelConn*);
static void (*bwf_PQcancelFinish)(PGcancelConn*);
static PGcancel* (*bwf_PQgetCancel)(PGconn*);
static int (*bwf_PQcancel)(PGcancel*, char*, int);
static void (*bwf_PQfreeCancel)(PGcancel*);
static pthread_once_t bwf_pq_once=PTHREAD_ONCE_INIT;
static void bwf_pq_load(void) {
  const char* paths[]={getenv("BWF_LIBPQ"),"libpq.dylib","/opt/homebrew/opt/libpq/lib/libpq.dylib","libpq.so.5"};
  for(size_t i=0;i<4 && !bwf_pq;i++) if(paths[i]) bwf_pq=dlopen(paths[i],RTLD_NOW|RTLD_LOCAL);
  if(!bwf_pq) return;
#define BWF_PQ(name) do { *(void**)(&bwf_##name)=dlsym(bwf_pq,#name); if(!bwf_##name) {bwf_pq=NULL; return;} } while(0)
  BWF_PQ(PQconnectdb); BWF_PQ(PQstatus); BWF_PQ(PQfinish); BWF_PQ(PQexec); BWF_PQ(PQexecParams);
  BWF_PQ(PQresultStatus); BWF_PQ(PQntuples); BWF_PQ(PQnfields); BWF_PQ(PQgetisnull);
  BWF_PQ(PQfname); BWF_PQ(PQftype);
  BWF_PQ(PQgetvalue); BWF_PQ(PQgetlength); BWF_PQ(PQcmdTuples); BWF_PQ(PQclear);
  BWF_PQ(PQtransactionStatus); BWF_PQ(PQresultErrorField);
  BWF_PQ(PQsocket); BWF_PQ(PQsetnonblocking); BWF_PQ(PQsendPrepare); BWF_PQ(PQsendQueryParams); BWF_PQ(PQsendQueryPrepared);
  BWF_PQ(PQflush); BWF_PQ(PQconsumeInput); BWF_PQ(PQisBusy); BWF_PQ(PQgetResult);
  BWF_PQ(PQgetCancel); BWF_PQ(PQcancel); BWF_PQ(PQfreeCancel);
#undef BWF_PQ
#define BWF_OPTIONAL_PQ(name) *(void**)(&bwf_##name)=dlsym(bwf_pq,#name)
  BWF_OPTIONAL_PQ(PQenterPipelineMode); BWF_OPTIONAL_PQ(PQexitPipelineMode);
  BWF_OPTIONAL_PQ(PQpipelineSync); BWF_OPTIONAL_PQ(PQsendPipelineSync);
  BWF_OPTIONAL_PQ(PQcancelCreate); BWF_OPTIONAL_PQ(PQcancelStart);
  BWF_OPTIONAL_PQ(PQcancelPoll); BWF_OPTIONAL_PQ(PQcancelSocket); BWF_OPTIONAL_PQ(PQcancelFinish);
#undef BWF_OPTIONAL_PQ
}
// Do not pass server messages or pointers into a cleared PGresult to Bend.
static void bwf_sqlstate(BwfBatch* b,PGresult* result) {
  if (b->error || !result) return;
  const char* state=bwf_PQresultErrorField(result,'C');
  if (!state) return;
  static const char* const codes[]={
    "SQLSTATE 23502","SQLSTATE 23503","SQLSTATE 23505","SQLSTATE 23514",
    "SQLSTATE 23P01","SQLSTATE 40001","SQLSTATE 40P01","SQLSTATE 57014"
  };
  for (size_t i=0;i<sizeof(codes)/sizeof(codes[0]);i++) {
    if (!strcmp(state,codes[i]+9)) { b->error=codes[i]; return; }
  }
}

static int bwf_complete(BwfBatch* b,PGconn* conn,int commit) {
  PGresult* r=bwf_PQexec(conn,commit ? "COMMIT" : "ROLLBACK");
  int ok=r && bwf_PQresultStatus(r)==BWF_COMMAND_OK;
  if (!ok) {
    bwf_sqlstate(b,r);
    if (!b->error) b->error="Could not finish PostgreSQL transaction";
  }
  if (r) bwf_PQclear(r);
  return ok;
}

static int bwf_command(PGconn* conn,const char* sql) {
  PGresult* r=bwf_PQexec(conn,sql); int ok=r && bwf_PQresultStatus(r)==1;
  if(r) bwf_PQclear(r); return ok;
}
static unsigned bwf_resolve_type(PGconn* conn,const char* name) {
  PGresult* r=bwf_PQexecParams(conn,"SELECT pg_catalog.to_regtype($1)::oid",1,NULL,&name,NULL,NULL,0);
  unsigned oid=0;
  if(r && bwf_PQresultStatus(r)==2 && bwf_PQntuples(r)==1 && !bwf_PQgetisnull(r,0,0))
    oid=(unsigned)strtoul(bwf_PQgetvalue(r,0,0),NULL,10);
  if(r) bwf_PQclear(r);
  return oid;
}
static char* bwf_array_json(const char* value, size_t length) {
  if(*value=='[') {
    const char* bound=strchr(value,']');
    if(!bound || bound[1]!='=') return NULL;
    value=bound+2;
  }
  if(*value!='{' || length>(SIZE_MAX-3)/8) return NULL;
  ++value;
  char* result=io_mem(malloc(length*8+3));
  char* out=result;
  *out++='[';
  while(*value && *value!='}') {
    if(*value=='{') goto bad;
    int quoted=*value=='"';
    int closed=!quoted;
    const char* start=value;
    if(quoted) ++value;
    if(!quoted && strncmp(value,"NULL",4)==0 && (value[4]==',' || value[4]=='}')) {
      memcpy(out,"null",4);
      out+=4;
      value+=4;
    } else {
      *out++='"';
      while(*value) {
        unsigned char c=(unsigned char)*value;
        if(quoted && c=='"') {
          ++value;
          closed=1;
          break;
        }
        if(!quoted && (c==',' || c=='}')) break;
        ++value;
        if(quoted && c=='\\') {
          if(!*value) goto bad;
          c=(unsigned char)*value++;
        }
        if(c=='"' || c=='\\') *out++='\\';
        if(c<32) {
          const char* hex="0123456789abcdef";
          memcpy(out,"\\u00",4);
          out[4]=hex[c>>4];
          out[5]=hex[c&15];
          out+=6;
        } else {
          *out++=(char)c;
        }
      }
      if(!closed || value==start) goto bad;
      *out++='"';
    }
    if(*value=='}') break;
    if(*value!=',' || value[1]=='}') goto bad;
    ++value;
    *out++=',';
  }
  if(*value!='}' || value[1]) goto bad;
  *out++=']';
  *out='\0';
  return result;
bad:
  free(result);
  return NULL;
}
static const char* bwf_check_result(BwfStatement* s,PGresult* r) {
  if(bwf_PQnfields(r)!=s->column_count) return "SQL result column count changed";
  int rows=bwf_PQntuples(r);
  if(s->cardinality==BWF_AFFECTED && !*bwf_PQcmdTuples(r))
    return "SQL command did not return an affected-row count";
  if((s->cardinality==BWF_ONE && rows!=1) || (s->cardinality==BWF_OPTIONAL && rows>1))
    return "SQL row count mismatch";
  for(int x=0;x<s->column_count;x++) {
    BwfColumn* column=&s->columns[x];
    if(bwf_PQftype(r,x)!=column->oid || strcmp(bwf_PQfname(r,x),column->name)!=0)
      return "SQL result column name or type changed";
    if(column->array && rows) {
      column->converted=io_mem(calloc((size_t)rows,sizeof(char*)));
      column->converted_count=rows;
    }
    for(int y=0;y<rows;y++) {
      if(bwf_PQgetisnull(r,y,x)) {
        if(!column->nullable) return "Unexpected SQL NULL";
      } else if(column->array) {
        column->converted[y]=bwf_array_json(bwf_PQgetvalue(r,y,x),(size_t)bwf_PQgetlength(r,y,x));
        if(!column->converted[y]) return "Expected a one-dimensional PostgreSQL array";
      }
    }
  }
  return NULL;
}
static int bwf_resolve_contract(PGconn* conn, BwfStatement* s) {
  for (int i=0; i<s->parameter_type_count; i++) {
    if (!s->parameter_types[i]) continue;
    s->parameter_oids[i]=bwf_resolve_type(conn,s->parameter_types[i]);
    if (!s->parameter_oids[i]) return 0;
  }
  for (int i=0; i<s->column_count; i++) {
    if (!s->columns[i].type_name) continue;
    s->columns[i].oid=bwf_resolve_type(conn,s->columns[i].type_name);
    if (!s->columns[i].oid) return 0;
  }
  return 1;
}

static int bwf_begin(PGconn* conn, int checked) {
  return bwf_command(conn, checked
    ? "BEGIN; SET LOCAL statement_timeout = '10s'; SET LOCAL standard_conforming_strings = on;"
      "SET LOCAL bytea_output = 'hex'; SET LOCAL array_nulls = on"
    : "BEGIN; SET LOCAL statement_timeout = '10s'");
}

static int bwf_statement_ok(BwfBatch* b, BwfStatement* s) {
  int status=s->result ? bwf_PQresultStatus(s->result) : -1;
  if (status!=BWF_COMMAND_OK && status!=BWF_TUPLES_OK) {
    bwf_sqlstate(b,s->result);
    return 0;
  }
  const char* error=s->checked ? bwf_check_result(s,s->result) : NULL;
  if (!b->error) b->error=error;
  return !error;
}

static int bwf_batch_statements(BwfBatch* b, PGconn* conn) {
  int ok=1;
  for (size_t i=0; ok && i<b->count; i++) {
    BwfStatement* s=&b->statements[i];
    ok=bwf_resolve_contract(conn,s);
    if (!ok) break;
    s->result=bwf_PQexecParams(conn,s->sql,s->count,s->parameter_oids,(const char* const*)s->params,NULL,NULL,0);
    ok=bwf_statement_ok(b,s);
  }
  return ok;
}

static void bwf_batch_call(BwfBatch* b) {
  PGconn* conn=bwf_PQconnectdb(b->database);
  if (!conn || bwf_PQstatus(conn)!=0) {
    b->error="PostgreSQL connection failed";
    if (conn) bwf_PQfinish(conn);
    return;
  }
  int ok=bwf_begin(conn,b->count && b->statements[0].checked);
  if (ok) ok=bwf_batch_statements(b,conn);
  if (ok) ok=bwf_complete(b,conn,1);
  if (!ok) {
    bwf_command(conn,"ROLLBACK");
    if (!b->error) b->error="PostgreSQL transaction failed";
  }
  bwf_PQfinish(conn);
}

enum { BWF_PREPARED_LIMIT=64 };
typedef struct {
  char* sql;
  unsigned* oids;
  int count;
  unsigned id;
} BwfPrepared;

typedef struct BwfSavepoint {
  struct BwfSavepoint* parent;
  unsigned handle;
} BwfSavepoint;

struct BwfSlot {
  PGconn* conn;
  unsigned lease, next_plan;
  BwfSavepoint* savepoint;
  int busy, finishing, failed, discard;
  atomic_int cancelled;
  BwfPrepared prepared[BWF_PREPARED_LIMIT];
  size_t prepared_count;
};

struct BwfPool {
  struct BwfPool* next;
  char* database;
  unsigned id, size, active;
  BwfSlot slots[];
};

static BwfPool* bwf_pools;
static BwfPool* bwf_application_pool;
static unsigned bwf_next_handle;
static pthread_mutex_t bwf_pool_lock=PTHREAD_MUTEX_INITIALIZER;

static unsigned bwf_new_handle(void) {
  return bwf_next_handle==UINT32_MAX ? 0 : ++bwf_next_handle;
}

static void bwf_clear_prepared(BwfSlot* slot) {
  for (size_t i=0; i<slot->prepared_count; i++) {
    free(slot->prepared[i].sql);
    free(slot->prepared[i].oids);
  }
  slot->prepared_count=0;
  slot->next_plan=0;
}

static void bwf_drop_slot(BwfSlot* slot) {
  if (slot->conn) bwf_PQfinish(slot->conn);
  slot->conn=NULL;
  bwf_clear_prepared(slot);
}

static void bwf_free_pool(BwfPool* pool) {
  BwfPool** link=&bwf_pools;
  while (*link!=pool) link=&(*link)->next;
  *link=pool->next;
  free(pool->database);
  free(pool);
}

static BwfSlot* bwf_find_lease(unsigned handle, BwfPool** owner) {
  if (!handle) return NULL;
  for (BwfPool* pool=bwf_pools; pool; pool=pool->next) {
    for (unsigned i=0; i<pool->size; i++) {
      BwfSlot* slot=&pool->slots[i];
      if (slot->lease==handle) {
        *owner=pool;
        return slot;
      }
      for (BwfSavepoint* scope=slot->savepoint; scope; scope=scope->parent) {
        if (scope->handle==handle) {
          *owner=pool;
          return slot;
        }
      }
    }
  }
  return NULL;
}

static void bwf_pop_savepoint(BwfSlot* slot) {
  BwfSavepoint* ended=slot->savepoint;
  slot->savepoint=ended->parent;
  free(ended);
}

static void bwf_release_slot(BwfPool* pool, BwfSlot* slot) {
  while (slot->savepoint) bwf_pop_savepoint(slot);
  slot->lease=0;
  slot->busy=0;
  slot->finishing=0;
  if (!pool->id) bwf_drop_slot(slot);
  if (--pool->active==0 && !pool->id) bwf_free_pool(pool);
}

static void bwf_open_call(BwfBatch* b) {
  if (b->option<1 || b->option>256) {
    b->error="PostgreSQL pool size must be between 1 and 256";
    return;
  }
  BwfPool* pool=io_mem(calloc(1,sizeof(*pool)+b->option*sizeof(BwfSlot)));
  pool->size=b->option;
  pool->database=io_mem(strdup(b->database));
  for (unsigned i=0; i<pool->size; i++) atomic_init(&pool->slots[i].cancelled,0);
  pthread_mutex_lock(&bwf_pool_lock);
  b->handle=0;
  if (b->operation==BWF_OPEN_APPLICATION && bwf_application_pool)
    b->error="Application database pool already open";
  else
    b->handle=pool->id=bwf_new_handle();
  if (pool->id) {
    pool->next=bwf_pools;
    bwf_pools=pool;
    if (b->operation==BWF_OPEN_APPLICATION) bwf_application_pool=pool;
  }
  pthread_mutex_unlock(&bwf_pool_lock);
  if (!b->handle) {
    free(pool->database);
    free(pool);
    if (!b->error) b->error="PostgreSQL handles exhausted";
  }
}

static void bwf_close_call(BwfBatch* b) {
  pthread_mutex_lock(&bwf_pool_lock);
  BwfPool* pool=bwf_pools;
  while (pool && (!pool->id || pool->id!=b->handle)) pool=pool->next;
  if (pool) {
    if (pool==bwf_application_pool) bwf_application_pool=NULL;
    pool->id=0;
    for (unsigned i=0; i<pool->size; i++)
      if (!pool->slots[i].lease) bwf_drop_slot(&pool->slots[i]);
    if (!pool->active) bwf_free_pool(pool);
  } else {
    b->error="PostgreSQL pool is closed";
  }
  pthread_mutex_unlock(&bwf_pool_lock);
}

static void bwf_reserve_slot(BwfBatch* b, IoWork* w) {
  pthread_mutex_lock(&bwf_pool_lock);
  BwfPool* pool=bwf_pools;
  while (pool && (!pool->id || pool->id!=b->handle)) pool=pool->next;
  BwfSlot* slot=NULL;
  if (pool) {
    for (unsigned i=0; i<pool->size; i++)
      if (!pool->slots[i].lease) {
        slot=&pool->slots[i];
        break;
      }
  }
  if (slot) {
    slot->lease=bwf_new_handle();
    if (slot->lease) {
      pool->active++;
      slot->busy=1;
      slot->failed=slot->discard=0;
      atomic_store(&slot->cancelled,0);
      b->pool=pool;
      b->slot=slot;
    } else {
      b->error="PostgreSQL handles exhausted";
    }
  } else if (pool) {
    w->code=BWF_BUSY;
    b->error="Timed out waiting for a PostgreSQL connection";
  } else {
    b->error="PostgreSQL pool is closed";
  }
  pthread_mutex_unlock(&bwf_pool_lock);
}

static void bwf_begin_call(BwfBatch* b) {
  BwfPool* pool=b->pool;
  BwfSlot* slot=b->slot;
  // A cached connection can go away while idle. Retry only before running user SQL.
  int checked=b->operation!=BWF_BATCH || (b->count && b->statements[0].checked);
  if (slot->conn && !bwf_begin(slot->conn,checked)) bwf_drop_slot(slot);
  if (!slot->conn) {
    slot->conn=bwf_PQconnectdb(pool->database);
    if (!slot->conn || bwf_PQstatus(slot->conn)!=0 || !bwf_begin(slot->conn,checked)) {
      b->error="Could not begin PostgreSQL transaction";
      bwf_drop_slot(slot);
    }
  }

  pthread_mutex_lock(&bwf_pool_lock);
  if (b->error) bwf_release_slot(pool,slot);
  else {
    b->handle=slot->lease;
    slot->busy=b->operation==BWF_BATCH;
  }
  pthread_mutex_unlock(&bwf_pool_lock);
}

static void bwf_cancel_call(BwfBatch* b) {
  pthread_mutex_lock(&bwf_pool_lock);
  BwfPool* owner=NULL;
  BwfSlot* slot=bwf_find_lease(b->handle,&owner);
  if (slot && !slot->finishing) atomic_store(&slot->cancelled,1);
  else b->error="PostgreSQL transaction has ended";
  pthread_mutex_unlock(&bwf_pool_lock);
}

static void bwf_cancel_server(PGconn* conn) {
  if (bwf_PQcancelCreate && bwf_PQcancelStart && bwf_PQcancelPoll && bwf_PQcancelSocket && bwf_PQcancelFinish) {
    PGcancelConn* cancel=bwf_PQcancelCreate(conn);
    if (!cancel) return;
    if (bwf_PQcancelStart(cancel)) {
      uint64_t deadline=io_tick()+3000000000ull;
      for (int state=2; (state==1 || state==2) && io_tick()<deadline;) {
        struct pollfd ready={.fd=bwf_PQcancelSocket(cancel),.events=state==1 ? POLLIN : POLLOUT};
        if (ready.fd<0) break;
        int status=poll(&ready,1,25);
        if (status<0 && errno!=EINTR) break;
        if (status>0) state=bwf_PQcancelPoll(cancel);
      }
    }
    bwf_PQcancelFinish(cancel);
    return;
  }
  PGcancel* cancel=bwf_PQgetCancel(conn);
  if (cancel) {
    char ignored[256];
    bwf_PQcancel(cancel,ignored,sizeof(ignored));
    bwf_PQfreeCancel(cancel);
  }
}

static int bwf_wait_result(BwfSlot* slot, PGresult** result) {
  PGconn* conn=slot->conn;
  for (;;) {
    if (atomic_load(&slot->cancelled)) return 0;
    int flush=bwf_PQflush(conn);
    if (flush<0) return 0;
    if (!bwf_PQisBusy(conn)) {
      *result=bwf_PQgetResult(conn);
      return 1;
    }
    struct pollfd ready={.fd=bwf_PQsocket(conn),.events=POLLIN | (flush ? POLLOUT : 0)};
    if (ready.fd<0) return 0;
    int status=poll(&ready,1,25);
    if (status<0 && errno!=EINTR) return 0;
    if (status>0 && (ready.revents & (POLLIN|POLLHUP|POLLERR|POLLNVAL))
        && !bwf_PQconsumeInput(conn)) return 0;
  }
}

static int bwf_receive_one(BwfSlot* slot, PGresult** result) {
  if (!bwf_wait_result(slot,result) || !*result) return 0;
  int status=bwf_PQresultStatus(*result);
  // COPY switches protocols and cannot be drained like a normal query.
  if (status==3 || status==4 || status==8) return 0;
  PGresult* end=NULL;
  if (!bwf_wait_result(slot,&end)) return 0;
  if (!end) return 1;
  bwf_PQclear(end);
  return 0;
}

static int bwf_same_statement(const BwfStatement* s, const char* sql, int count, const unsigned* oids) {
  return s->count==count && strcmp(s->sql,sql)==0
    && (!count || memcmp(s->parameter_oids,oids,(size_t)count*sizeof(*oids))==0);
}

static void bwf_cache_statement(BwfSlot* slot, const BwfStatement* s, unsigned id) {
  BwfPrepared* item=&slot->prepared[slot->prepared_count++];
  item->id=id;
  item->count=s->count;
  item->sql=io_mem(strdup(s->sql));
  item->oids=NULL;
  if (item->count) {
    size_t bytes=(size_t)item->count*sizeof(*item->oids);
    item->oids=io_mem(malloc(bytes));
    memcpy(item->oids,s->parameter_oids,bytes);
  }
}

static void bwf_plan_name(char name[32], unsigned id) {
  snprintf(name,32,"bwf_%u",id);
}

static void bwf_query_error(BwfBatch* b, BwfSlot* slot, PGresult* result) {
  const char* state=bwf_PQresultErrorField(result,'C');  // PG_DIAG_SQLSTATE
  if (state && (!strcmp(state,"26000") || !strcmp(state,"0A000") || !strcmp(state,"42P05"))) slot->discard=1;
  bwf_sqlstate(b,result);
  if (!b->error) b->error="PostgreSQL statement failed";
}

static int bwf_send_pooled(BwfSlot* slot, const BwfStatement* s, unsigned id) {
  if (!id)
    return bwf_PQsendQueryParams(slot->conn,s->sql,s->count,s->parameter_oids,
      (const char* const*)s->params,NULL,NULL,0);
  char name[32];
  bwf_plan_name(name,id);
  return bwf_PQsendQueryPrepared(slot->conn,name,s->count,(const char* const*)s->params,NULL,NULL,0);
}

typedef struct { unsigned id; int prepare; } BwfPlan;

static int bwf_prepare(BwfSlot* slot, const BwfStatement* s, unsigned id) {
  char name[32];
  bwf_plan_name(name,id);
  return bwf_PQsendPrepare(slot->conn,name,s->sql,s->count,s->parameter_oids);
}

static int bwf_receive_prepare(BwfBatch* b, BwfSlot* slot, const BwfStatement* s, unsigned id) {
  PGresult* result=NULL;
  int drained=bwf_receive_one(slot,&result);
  if (drained && bwf_PQresultStatus(result)==BWF_COMMAND_OK) bwf_cache_statement(slot,s,id);
  else if (drained) bwf_query_error(b,slot,result);
  if (result) bwf_PQclear(result);
  return drained;
}

static int bwf_pipeline_sync(BwfSlot* slot) {
  int sent=bwf_PQsendPipelineSync ? bwf_PQsendPipelineSync(slot->conn) : bwf_PQpipelineSync(slot->conn);
  return sent;
}

static int bwf_pooled_queries(BwfBatch* b, BwfSlot* slot, BwfPlan* plans) {
  PGconn* conn=slot->conn;
  int pipeline=b->operation==BWF_PIPELINE;
  if (pipeline && !bwf_PQenterPipelineMode(conn)) return 0;
  for (size_t i=0; i<b->count; i++) {
    BwfStatement* s=&b->statements[i];
    if (atomic_load(&slot->cancelled)) return 0;
    if (plans[i].prepare) {
      if (!bwf_prepare(slot,s,plans[i].id)) return 0;
      if (!pipeline) {
        if (!bwf_receive_prepare(b,slot,s,plans[i].id)) return 0;
        if (b->error) return 1;
      }
    }
    if (!bwf_send_pooled(slot,s,plans[i].id)) return 0;
    if (!pipeline) {
      if (!bwf_receive_one(slot,&s->result)) return 0;
      if (!bwf_statement_ok(b,s)) bwf_query_error(b,slot,s->result);
    }
  }
  if (!pipeline) return 1;
  if (!bwf_pipeline_sync(slot)) return 0;
  for (size_t i=0; i<b->count; i++) {
    BwfStatement* s=&b->statements[i];
    if (plans[i].prepare && !bwf_receive_prepare(b,slot,s,plans[i].id)) return 0;
    if (!bwf_receive_one(slot,&s->result)) return 0;
    if (!bwf_statement_ok(b,s)) bwf_query_error(b,slot,s->result);
  }
  PGresult* sync=NULL;
  int received=bwf_wait_result(slot,&sync) && sync && bwf_PQresultStatus(sync)==BWF_PIPELINE_SYNC;
  if (sync) bwf_PQclear(sync);
  return received && bwf_PQexitPipelineMode(conn);
}

static void bwf_execute_call(BwfBatch* b, BwfSlot* slot) {
  if (slot->failed || atomic_load(&slot->cancelled)) {
    b->error=atomic_load(&slot->cancelled) ? "PostgreSQL query cancelled" : "PostgreSQL transaction already failed";
    return;
  }
  if (b->operation==BWF_PIPELINE && (!bwf_PQenterPipelineMode || !bwf_PQexitPipelineMode || !bwf_PQpipelineSync)) {
    b->error="PostgreSQL pipeline requires libpq 14 or later";
    return;
  }
  if (!b->count) return;
  for (size_t i=0; i<b->count; i++) {
    BwfStatement* s=&b->statements[i];
    if (!s->checked || !bwf_resolve_contract(slot->conn,s)) {
      b->error="Could not resolve checked PostgreSQL statement types";
      return;
    }
  }
  BwfPlan* plans=io_mem(calloc(b->count,sizeof(*plans)));
  size_t pending[BWF_PREPARED_LIMIT], pending_count=0;
  for (size_t i=0; i<b->count; i++) {
    BwfStatement* s=&b->statements[i];
    for (size_t j=0; j<slot->prepared_count && !plans[i].id; j++) {
      BwfPrepared* item=&slot->prepared[j];
      if (bwf_same_statement(s,item->sql,item->count,item->oids)) plans[i].id=item->id;
    }
    for (size_t j=0; j<pending_count && !plans[i].id; j++) {
      size_t index=pending[j];
      BwfStatement* previous=&b->statements[index];
      if (bwf_same_statement(s,previous->sql,previous->count,previous->parameter_oids))
        plans[i].id=plans[index].id;
    }
    if (!plans[i].id && slot->prepared_count+pending_count<BWF_PREPARED_LIMIT && slot->next_plan<UINT32_MAX) {
      plans[i]=(BwfPlan){.id=++slot->next_plan,.prepare=1};
      pending[pending_count++]=i;
    }
  }
  if (bwf_PQsetnonblocking(slot->conn,1)!=0 || !bwf_pooled_queries(b,slot,plans)
      || bwf_PQsetnonblocking(slot->conn,0)!=0) {
    slot->discard=1;
    if (!b->error) b->error="PostgreSQL connection lost or protocol interrupted";
  }
  free(plans);
  if (atomic_load(&slot->cancelled)) {
    bwf_cancel_server(slot->conn);
    slot->discard=1;
    b->error="PostgreSQL query cancelled";
  }
}

static void bwf_finish_call(BwfBatch* b, BwfSlot* slot) {
  // A late cancellation may still reach this backend after the last result.
  if (atomic_load(&slot->cancelled)) slot->discard=1;
  if (slot->discard) {
    if (b->option) b->error=atomic_load(&slot->cancelled)
      ? "PostgreSQL query cancelled" : "PostgreSQL transaction lost";
    bwf_drop_slot(slot);
    return;
  }
  int commit=b->option && !slot->failed && bwf_PQtransactionStatus(slot->conn)==BWF_TX_INTRANS;
  if (b->option && !commit) b->error="PostgreSQL transaction already failed";
  if (!bwf_complete(b,slot->conn,commit)) {
    bwf_PQfinish(slot->conn);
    slot->conn=NULL;
  }
  // Reset session state while keeping server-prepared statements on this connection.
  if (!slot->conn || bwf_PQtransactionStatus(slot->conn)!=BWF_TX_IDLE || !bwf_command(slot->conn,
      "SET SESSION AUTHORIZATION DEFAULT; RESET ALL; CLOSE ALL; UNLISTEN *;"
      "SELECT pg_catalog.pg_advisory_unlock_all(); DISCARD TEMP; DISCARD SEQUENCES"))
    bwf_drop_slot(slot);
}

static void bwf_open_savepoint(BwfBatch* b, BwfSlot* slot) {
  if (slot->failed || slot->discard || atomic_load(&slot->cancelled)
      || bwf_PQtransactionStatus(slot->conn)!=BWF_TX_INTRANS) {
    b->error="Cannot create a savepoint in a failed PostgreSQL transaction";
    return;
  }
  char sql[64];
  snprintf(sql,sizeof(sql),"SAVEPOINT bwf_savepoint_%u",b->savepoint);
  if (!bwf_command(slot->conn,sql)) b->error="Could not create PostgreSQL savepoint";
}

static void bwf_end_savepoint(BwfBatch* b, BwfSlot* slot) {
  if (slot->discard || atomic_load(&slot->cancelled)) {
    b->error="PostgreSQL transaction lost or cancelled";
    return;
  }

  unsigned handle=b->handle;
  b->handle=0;
  char sql[128];
  if (b->option && !slot->failed && bwf_PQtransactionStatus(slot->conn)==BWF_TX_INTRANS) {
    snprintf(sql,sizeof(sql),"RELEASE SAVEPOINT bwf_savepoint_%u",handle);
    if (bwf_command(slot->conn,sql)) return;
  }

  snprintf(sql,sizeof(sql),"ROLLBACK TO SAVEPOINT bwf_savepoint_%u; RELEASE SAVEPOINT bwf_savepoint_%u",handle,handle);
  if (!bwf_command(slot->conn,sql) || bwf_PQtransactionStatus(slot->conn)!=BWF_TX_INTRANS) {
    slot->discard=1;
    b->error="Could not roll back PostgreSQL savepoint";
    return;
  }
  slot->failed=0;
  // A successful action can hide an aborted subtransaction. Report the rollback.
  b->handle=b->option;
}

static void bwf_reserve_lease(BwfBatch* b, IoWork* w) {
  pthread_mutex_lock(&bwf_pool_lock);
  BwfPool* owner=NULL;
  BwfSlot* slot=bwf_find_lease(b->handle,&owner);
  if (!slot || slot->busy) {
    if (slot && b->operation==BWF_FINISH && !slot->finishing) {
      atomic_store(&slot->cancelled,1);
      w->code=BWF_BUSY;
    }
    b->error=slot ? "PostgreSQL transaction already has an active operation" : "PostgreSQL transaction has ended";
    pthread_mutex_unlock(&bwf_pool_lock);
    return;
  }
  unsigned current=slot->savepoint ? slot->savepoint->handle : slot->lease;
  if ((b->operation==BWF_FINISH && b->handle!=slot->lease)
      || (b->operation!=BWF_FINISH && b->handle!=current)
      || (b->operation==BWF_END_SAVEPOINT && !slot->savepoint)) {
    b->error="PostgreSQL transaction scope is not active";
    pthread_mutex_unlock(&bwf_pool_lock);
    return;
  }
  if (b->operation==BWF_SAVEPOINT) {
    b->savepoint=bwf_new_handle();
    if (!b->savepoint) {
      b->error="PostgreSQL handles exhausted";
      pthread_mutex_unlock(&bwf_pool_lock);
      return;
    }
  }
  slot->busy=1;
  slot->finishing=b->operation==BWF_FINISH;
  b->pool=owner;
  b->slot=slot;
  pthread_mutex_unlock(&bwf_pool_lock);
}

static void bwf_lease_call(BwfBatch* b) {
  BwfSlot* slot=b->slot;
  switch (b->operation) {
    case BWF_FINISH:
      if (slot->savepoint) slot->failed=1;
      bwf_finish_call(b,slot);
      break;
    case BWF_SAVEPOINT: bwf_open_savepoint(b,slot); break;
    case BWF_END_SAVEPOINT: bwf_end_savepoint(b,slot); break;
    default:
      if (!b->error) bwf_execute_call(b,slot);
      break;
  }

  pthread_mutex_lock(&bwf_pool_lock);
  if (slot->finishing) {
    bwf_release_slot(b->pool,slot);
  } else {
    if (b->operation==BWF_END_SAVEPOINT) bwf_pop_savepoint(slot);
    if ((b->operation==BWF_SAVEPOINT || b->operation==BWF_END_SAVEPOINT) && atomic_load(&slot->cancelled))
      b->error="PostgreSQL query cancelled";
    if (b->operation==BWF_SAVEPOINT && !b->error) {
      BwfSavepoint* scope=io_mem(malloc(sizeof(*scope)));
      *scope=(BwfSavepoint){.parent=slot->savepoint,.handle=b->savepoint};
      slot->savepoint=scope;
      b->handle=scope->handle;
    }
    if (b->error) slot->failed=1;
    slot->busy=0;
  }
  pthread_mutex_unlock(&bwf_pool_lock);
}

// Raw batches can change session state (including prepared statement names).
// Return an idle, fully reset connection before another caller can borrow it.
static void bwf_pooled_batch(BwfBatch* b) {
  bwf_begin_call(b);
  if (b->error) return; // begin released its reservation
  BwfSlot* slot=b->slot;
  if (b->count==1 && b->statements[0].checked) {
    bwf_execute_call(b,slot);
    b->option=!b->error;
    bwf_finish_call(b,slot);
  } else {
    int ok=bwf_batch_statements(b,slot->conn);
    if (!bwf_complete(b,slot->conn,ok)) {
      bwf_drop_slot(slot);
    } else if (!bwf_command(slot->conn,"DISCARD ALL")) {
      bwf_drop_slot(slot);
    } else {
      bwf_clear_prepared(slot);
    }
    if (!ok && !b->error) b->error="PostgreSQL transaction failed";
  }
  pthread_mutex_lock(&bwf_pool_lock);
  bwf_release_slot(b->pool,slot);
  pthread_mutex_unlock(&bwf_pool_lock);
  b->handle=0;
}

static void bwf_transaction_call(IoWork* w) {
  BwfBatch* b=(BwfBatch*)w->data;
  pthread_once(&bwf_pq_once,bwf_pq_load);
  if (!bwf_pq) {
    b->error="libpq unavailable; set BWF_LIBPQ";
    w->code=BWF_ERROR;
    return;
  }
  if (b->error && (b->operation!=BWF_EXECUTE && b->operation!=BWF_PIPELINE)) {
    w->code=BWF_ERROR;
    return;
  }
  switch (b->operation) {
    case BWF_OPEN: case BWF_OPEN_APPLICATION: bwf_open_call(b); break;
    case BWF_CLOSE: bwf_close_call(b); break;
    case BWF_BEGIN: bwf_begin_call(b); break;
    case BWF_FINISH: case BWF_EXECUTE: case BWF_PIPELINE:
    case BWF_SAVEPOINT: case BWF_END_SAVEPOINT: bwf_lease_call(b); break;
    case BWF_BATCH:
      if (b->slot) bwf_pooled_batch(b); else bwf_batch_call(b);
      break;
    default: b->error="Unknown PostgreSQL operation";
  }
  if (b->error && !w->code) w->code=BWF_ERROR;
}

static Term bwf_transaction_pack(Env e,IoWork* w) {
  BwfBatch* b=(BwfBatch*)w->data;
  Term tables=term_pak(CID_NIL,0);
  if(!w->code) for(size_t i=b->count;i>0;i--) {
    BwfStatement* s=&b->statements[i-1];
    PGresult* r=s->result; Term rows=term_pak(CID_NIL,0);
    if(s->checked && s->cardinality==BWF_AFFECTED) {
      const char* count=bwf_PQcmdTuples(r);
      Term cell=io_box(e,CID_SOME,io_str(e,count,strlen(count)));
      Term line=io_node(e,CID_CON,cell,term_pak(CID_NIL,0));
      rows=io_node(e,CID_CON,line,rows);
    }
    for(int y=bwf_PQntuples(r);y>0;y--) {
      Term cells=term_pak(CID_NIL,0);
      for(int x=bwf_PQnfields(r);x>0;x--) {
        Term cell=term_pak(CID_NONE,0);
        if(!bwf_PQgetisnull(r,y-1,x-1)) {
          const char* decoded=s->checked && s->columns[x-1].array ? s->columns[x-1].converted[y-1] : NULL;
          const char* raw=decoded?decoded:bwf_PQgetvalue(r,y-1,x-1);
          size_t length=decoded?strlen(decoded):(size_t)bwf_PQgetlength(r,y-1,x-1);
          cell=io_box(e,CID_SOME,io_str(e,raw,length));
        }
        cells=io_node(e,CID_CON,cell,cells);
      }
      rows=io_node(e,CID_CON,cells,rows);
    }
    tables=io_node(e,CID_CON,rows,tables);
  }
  Term out=w->code?io_fail(e,w->code,b->error):io_done(e,io_tup(e,(Term)b->handle,tables));
  for(size_t i=0;i<b->count;i++) {
    BwfStatement* s=&b->statements[i]; free(s->sql);
    for(int j=0;j<s->count;j++) free(s->params[j]);
    free(s->params); if(s->result) bwf_PQclear(s->result);
    for(int x=0;x<s->column_count;x++) {
      free(s->columns[x].name);
      free(s->columns[x].type_name);
      for(int y=0;y<s->columns[x].converted_count;y++) free(s->columns[x].converted[y]);
      free(s->columns[x].converted);
    }
    for(int j=0;j<s->parameter_type_count;j++) free(s->parameter_types[j]);
    free(s->parameter_types);
    free(s->columns);
    free(s->parameter_oids);
  }
  free(b->database);
  free(b->statements);
  free(b);
  return out;
}
static Term bwf_schedule(Env e, IoWork* w);

static Term bwf_retry_pool(Env e, IoWork* w) {
  BwfBatch* b=(BwfBatch*)w->data;
  b->error=NULL;
  w->code=0;
  return bwf_schedule(e,w);
}

// Reserve on the event loop before launching a worker, whose pack must return a value.
static Term bwf_schedule(Env e, IoWork* w) {
  BwfBatch* b=(BwfBatch*)w->data;
  if ((b->operation==BWF_BEGIN || (b->operation==BWF_BATCH && b->handle)) && !b->error) bwf_reserve_slot(b,w);
  if (b->operation==BWF_FINISH || b->operation==BWF_EXECUTE || b->operation==BWF_PIPELINE
      || (b->operation==BWF_SAVEPOINT && !b->error) || (b->operation==BWF_END_SAVEPOINT && !b->error))
    bwf_reserve_lease(b,w);
  if (w->code==BWF_BUSY) {
    uint64_t now=io_tick();
    if (b->operation==BWF_FINISH || now<b->deadline)
      return io_wait_on(w,-1,0,now+10000000ull,bwf_retry_pool);
  }
  if (b->error && !b->slot) {
    if (!w->code) w->code=BWF_ERROR;
    return bwf_transaction_pack(e,w);
  }
  return io_work(w,bwf_transaction_call,bwf_transaction_pack);
}

static void bwf_read_contract(Env e,BwfBatch* b,BwfStatement* s,Term* fields) {
  s->checked=(int)fields[2];
  if (!s->checked) return;
  s->cardinality=(unsigned)fields[5];
  Term xs=fields[3];
  while(term_aux(xs)==CID_CON) {
    Term pair[2];
    spare_free(e,cls_fit(2),ctr_take(e,xs,2,pair)); xs=pair[1];
    s->parameter_oids=io_mem(realloc(s->parameter_oids,(s->parameter_count+1)*sizeof(unsigned)));
    s->parameter_oids[s->parameter_count++]=(unsigned)pair[0];
  }
  xs=fields[4];
  while(term_aux(xs)==CID_CON) {
    Term pair[2],column[5]; uint64_t len;
    spare_free(e,cls_fit(2),ctr_take(e,xs,2,pair)); xs=pair[1];
    spare_free(e,cls_fit(5),ctr_take(e,pair[0],5,column));
    s->columns=io_mem(realloc(s->columns,(s->column_count+1)*sizeof(BwfColumn)));
    char* name=io_cstr(e,column[0],&len);
    if(io_nul(name,len)) b->error="NUL in SQL column name";
    /* Bend passes Bool fields to native effects as 0 or 1. */
    BwfColumn item={.name=name,.oid=(unsigned)column[1],.nullable=column[2]==1,.array=column[3]==1};
    item.type_name=io_cstr(e,column[4],&len);
    if(io_nul(item.type_name,len)) b->error="NUL in SQL type name";
    if(!len) {
      free(item.type_name);
      item.type_name=NULL;
    }
    s->columns[s->column_count++]=item;
  }
  for(xs=fields[6];term_aux(xs)==CID_CON;) {
    Term pair[2]; uint64_t len;
    spare_free(e,cls_fit(2),ctr_take(e,xs,2,pair)); xs=pair[1];
    char* name=NULL;
    if(term_aux(pair[0])==CID_SOME) {
      Term item[1];
      spare_free(e,cls_fit(1),ctr_take(e,pair[0],1,item));
      name=io_cstr(e,item[0],&len);
      if(io_nul(name,len)) b->error="NUL in SQL type name";
    }
    s->parameter_types=io_mem(realloc(s->parameter_types,(s->parameter_type_count+1)*sizeof(char*)));
    s->parameter_types[s->parameter_type_count++]=name;
  }
  if(s->parameter_type_count && s->parameter_count!=s->parameter_type_count)
    b->error="SQL parameter type count mismatch";
  if(s->parameter_count!=s->count)
    b->error="SQL parameter count mismatch";
}

Term pool_native_run(Env e,Term* f,IoWork* w) {
  w->code=0;
  BwfBatch* b=io_mem(calloc(1,sizeof(*b))); uint64_t len;
  b->operation=(unsigned)f[0];
  b->handle=(unsigned)f[1];
  b->option=(unsigned)f[2];

  b->database=io_cstr(e,f[3],&len);
  if(io_nul(b->database,len)) b->error="NUL in connection configuration";
  if (b->operation==BWF_BATCH || b->operation==BWF_APPLICATION_BATCH || b->operation==BWF_APPLICATION_BEGIN) {
    int implicit=b->operation!=BWF_BATCH;
    b->operation=b->operation==BWF_APPLICATION_BEGIN ? BWF_BEGIN : BWF_BATCH;
    pthread_mutex_lock(&bwf_pool_lock);
    BwfPool* pool=bwf_application_pool;
    b->handle=pool && (implicit || !strcmp(pool->database,b->database)) ? pool->id : 0;
    if (implicit && !pool) b->error="SQL requires an open application database pool";
    pthread_mutex_unlock(&bwf_pool_lock);
  }
  if (b->operation==BWF_BEGIN || (b->operation==BWF_BATCH && b->handle))
    b->deadline=io_tick()+5000000000ull;
  Term xs=f[4];
  while(term_aux(xs)==CID_CON) {
    Term pair[2],request[7]; spare_free(e,cls_fit(2),ctr_take(e,xs,2,pair)); xs=pair[1];
    spare_free(e,cls_fit(7),ctr_take(e,pair[0],7,request));
    b->statements=io_mem(realloc(b->statements,(b->count+1)*sizeof(BwfStatement)));
    BwfStatement* s=&b->statements[b->count++]; memset(s,0,sizeof(*s));
    s->sql=io_cstr(e,request[0],&len); if(io_nul(s->sql,len)) b->error="NUL in SQL";
    Term ps=request[1];
    while(term_aux(ps)==CID_CON) {
      Term pp[2]; spare_free(e,cls_fit(2),ctr_take(e,ps,2,pp)); ps=pp[1];
      char* val=NULL;
      if(term_aux(pp[0])==CID_SOME) {
        Term one[1]; spare_free(e,cls_fit(1),ctr_take(e,pp[0],1,one));
        val=io_cstr(e,one[0],&len); if(io_nul(val,len)) b->error="NUL in SQL parameter";
      }
      s->params=io_mem(realloc(s->params,(s->count+1)*sizeof(char*))); s->params[s->count++]=val;
      if(s->count>65535) b->error="Too many SQL parameters";
    }
    bwf_read_contract(e,b,s,request);
  }
  if ((b->operation==BWF_BATCH && b->option && b->count!=1)
      || (b->operation==BWF_EXECUTE && b->count!=1)
      || (b->operation!=BWF_EXECUTE && b->operation!=BWF_PIPELINE && b->operation!=BWF_BATCH && b->count))
    b->error="Invalid PostgreSQL operation or statement count";
  w->data=(char*)b;
  if (b->operation==BWF_CANCEL) {
    if (!b->error) bwf_cancel_call(b);
    w->code=b->error?BWF_ERROR:0;
    return bwf_transaction_pack(e,w);
  }
  return bwf_schedule(e,w);
}
static void __attribute__((constructor)) pool_native_use(void) {
#ifdef CID_UNIT
  io_eff(CID_POOL_NATIVE, pool_native_run, 0);
#else
  io_eff(CID(pool_native), pool_native_run);
#endif
}
