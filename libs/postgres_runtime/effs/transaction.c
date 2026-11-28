#include <dlfcn.h>
typedef struct pg_conn PGconn;
typedef struct pg_result PGresult;
typedef struct { char* sql; int count; char** params; PGresult* result; } BwfStatement;
typedef struct { char* database; size_t count; BwfStatement* statements; const char* error; } BwfBatch;
static void* bwf_pq;
static PGconn* (*bwf_PQconnectdb)(const char*);
static int (*bwf_PQstatus)(const PGconn*);
static void (*bwf_PQfinish)(PGconn*);
static PGresult* (*bwf_PQexec)(PGconn*, const char*);
static PGresult* (*bwf_PQexecParams)(PGconn*,const char*,int,const unsigned*,const char* const*,const int*,const int*,int);
static int (*bwf_PQresultStatus)(const PGresult*);
static int (*bwf_PQntuples)(const PGresult*);
static int (*bwf_PQnfields)(const PGresult*);
static int (*bwf_PQgetisnull)(const PGresult*,int,int);
static char* (*bwf_PQgetvalue)(const PGresult*,int,int);
static int (*bwf_PQgetlength)(const PGresult*,int,int);
static void (*bwf_PQclear)(PGresult*);
static pthread_once_t bwf_pq_once=PTHREAD_ONCE_INIT;
static void bwf_pq_load(void) {
  const char* paths[]={getenv("BWF_LIBPQ"),"libpq.dylib","/opt/homebrew/opt/libpq/lib/libpq.dylib","libpq.so.5"};
  for(size_t i=0;i<4 && !bwf_pq;i++) if(paths[i]) bwf_pq=dlopen(paths[i],RTLD_NOW|RTLD_LOCAL);
  if(!bwf_pq) return;
#define BWF_PQ(name) do { *(void**)(&bwf_##name)=dlsym(bwf_pq,#name); if(!bwf_##name) {bwf_pq=NULL; return;} } while(0)
  BWF_PQ(PQconnectdb); BWF_PQ(PQstatus); BWF_PQ(PQfinish); BWF_PQ(PQexec); BWF_PQ(PQexecParams);
  BWF_PQ(PQresultStatus); BWF_PQ(PQntuples); BWF_PQ(PQnfields); BWF_PQ(PQgetisnull);
  BWF_PQ(PQgetvalue); BWF_PQ(PQgetlength); BWF_PQ(PQclear);
#undef BWF_PQ
}
static int bwf_command(PGconn* conn,const char* sql) {
  PGresult* r=bwf_PQexec(conn,sql); int ok=r && bwf_PQresultStatus(r)==1;
  if(r) bwf_PQclear(r); return ok;
}
static void bwf_transaction_call(IoWork* w) {
  BwfBatch* b=(BwfBatch*)w->data;
  if(b->error) {w->code=1; return;}
  pthread_once(&bwf_pq_once,bwf_pq_load);
  if(!bwf_pq) {b->error="libpq unavailable; set BWF_LIBPQ"; w->code=1; return;}
  PGconn* conn=bwf_PQconnectdb(b->database);
  if(!conn || bwf_PQstatus(conn)!=0) {b->error="PostgreSQL connection failed"; w->code=1; if(conn) bwf_PQfinish(conn); return;}
  int ok=bwf_command(conn,"BEGIN") && bwf_command(conn,"SET LOCAL statement_timeout = '10s'");
  for(size_t i=0;ok && i<b->count;i++) {
    BwfStatement* s=&b->statements[i];
    s->result=bwf_PQexecParams(conn,s->sql,s->count,NULL,(const char* const*)s->params,NULL,NULL,0);
    int status=s->result?bwf_PQresultStatus(s->result):-1;
    ok=status==1 || status==2;
  }
  if(ok) ok=bwf_command(conn,"COMMIT");
  if(!ok) {bwf_command(conn,"ROLLBACK"); b->error="PostgreSQL transaction failed"; w->code=1;}
  bwf_PQfinish(conn);
}
static Term bwf_transaction_pack(Env e,IoWork* w) {
  BwfBatch* b=(BwfBatch*)w->data; Term tables=term_pak(CID_NIL,0);
  if(!w->code) for(size_t i=b->count;i>0;i--) {
    PGresult* r=b->statements[i-1].result; Term rows=term_pak(CID_NIL,0);
    for(int y=bwf_PQntuples(r);y>0;y--) {
      Term cells=term_pak(CID_NIL,0);
      for(int x=bwf_PQnfields(r);x>0;x--) {
        Term cell=bwf_PQgetisnull(r,y-1,x-1)?term_pak(CID_NONE,0):io_box(e,CID_SOME,io_str(e,bwf_PQgetvalue(r,y-1,x-1),bwf_PQgetlength(r,y-1,x-1)));
        cells=io_node(e,CID_CON,cell,cells);
      }
      rows=io_node(e,CID_CON,cells,rows);
    }
    tables=io_node(e,CID_CON,rows,tables);
  }
  Term out=w->code?io_fail(e,w->code,b->error):io_done(e,tables);
  for(size_t i=0;i<b->count;i++) {
    BwfStatement* s=&b->statements[i]; free(s->sql);
    for(int j=0;j<s->count;j++) free(s->params[j]);
    free(s->params); if(s->result) bwf_PQclear(s->result);
  }
  free(b->database); free(b->statements); free(b); return out;
}
Term transaction_run(Env e,Term* f,IoWork* w) {
  BwfBatch* b=io_mem(calloc(1,sizeof(*b))); uint64_t len;
  b->database=io_cstr(e,f[0],&len);
  if(io_nul(b->database,len)) b->error="NUL in connection configuration";
  Term xs=f[1];
  while(term_aux(xs)==CID_CON) {
    Term pair[2],st[2]; spare_free(e,cls_fit(2),ctr_take(e,xs,2,pair)); xs=pair[1];
    spare_free(e,cls_fit(2),ctr_take(e,pair[0],2,st));
    b->statements=io_mem(realloc(b->statements,(b->count+1)*sizeof(BwfStatement)));
    BwfStatement* s=&b->statements[b->count++]; memset(s,0,sizeof(*s));
    s->sql=io_cstr(e,st[0],&len); if(io_nul(s->sql,len)) b->error="NUL in SQL";
    Term ps=st[1];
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
  }
  w->data=(char*)b; return io_work(w,bwf_transaction_call,bwf_transaction_pack);
}
static void __attribute__((constructor)) transaction_use(void) {io_eff(CID_TRANSACTION,transaction_run,0);}
