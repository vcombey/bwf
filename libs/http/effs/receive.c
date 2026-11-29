#include <ctype.h>
#include <strings.h>

// One bounded HTTP/1.1 request per connection. Framing is byte based.
static int bwf_frame(char* data, size_t headers, size_t max, size_t* length) {
  size_t count = 0, host = 0; *length = 0;
  char* p = strstr(data, "\r\n");
  if (!p) return 400;
  p += 2;
  while (p < data + headers - 2) {
    char* end = strstr(p, "\r\n");
    char* colon = memchr(p, ':', end ? (size_t)(end-p) : 0);
    if (!end || !colon || colon == p) return 400;
    size_t key = (size_t)(colon-p);
    if (key == 17 && !strncasecmp(p, "transfer-encoding", key)) return 400;
    if (key == 4 && !strncasecmp(p, "host", key)) { if (++host > 1 || colon+1 == end) return 400; }
    if (key == 14 && !strncasecmp(p, "content-length", key)) {
      if (++count > 1) return 400;
      char* v = colon+1; while (v < end && (*v == ' ' || *v == '\t')) ++v;
      if (v == end || !isdigit((unsigned char)*v)) return 400;
      size_t size = 0;
      while (v < end && isdigit((unsigned char)*v)) {
        unsigned d = *v++ - '0';
        if (size > max/10 || size*10+d > max) return 413;
        size = size*10+d;
      }
      while (v < end && (*v == ' ' || *v == '\t')) ++v;
      if (v != end) return 400;
      *length = size;
    }
    p = end+2;
  }
  return host == 1 ? 0 : 400;
}

static int bwf_utf8(const unsigned char* s, size_t n) {
  unsigned pending=0, code=0, minimum=0;
  for (size_t i=0;i<n;i++) {
    unsigned b=s[i];
    if (!pending) {
      if (b < 128) { if (!b) return 0; continue; }
      if (b>=194 && b<=223) {pending=1; code=b-192; minimum=128;}
      else if(b>=224 && b<=239) {pending=2; code=b-224; minimum=2048;}
      else if(b>=240 && b<=244) {pending=3; code=b-240; minimum=65536;}
      else return 0;
    } else {
      if(b<128 || b>191) return 0;
      code=code*64+b-128;
      if (!--pending && (code<minimum || code>1114111 || (code>=55296 && code<=57343))) return 0;
    }
  }
  return !pending;
}

static void bwf_receive_call(IoWork* w) {
  size_t cap=(size_t)w->word+16384, used=0, end=0, body=0;
  char* buf=w->data; uint64_t deadline=io_tick()+(uint64_t)w->made*1000000;
  while (1) {
    uint64_t now=io_tick();
    if (now >= deadline) { w->code=408; break; }
    struct pollfd pfd = { .fd=(int)w->hand, .events=POLLIN };
    int ready=poll(&pfd,1,(int)((deadline-now)/1000000+1));
    if (ready<0 && errno==EINTR) continue;
    if (ready<=0) {w->code=ready==0?408:400; break;}
    ssize_t got=recv((int)w->hand,buf+used,cap-used,0);
    if (got<0 && (errno==EAGAIN || errno==EINTR)) continue;
    if (got<=0) {w->code=400; break;}
    used+=(size_t)got; buf[used]=0;
    if (!end) {
      char* sep=strstr(buf,"\r\n\r\n");
      if (sep) {
        end=(size_t)(sep-buf)+4;
        if(end>16384) {w->code=431; break;}
        w->code=bwf_frame(buf,end,w->word,&body);
        if(w->code) break;
      } else if(used>=16384) {w->code=431; break;}
    }
    if(end && used>=end+body) {
      w->size=end+body;
      if (!bwf_utf8((unsigned char*)buf,w->size)) w->code=400;
      break;
    }
    if(used==cap) {w->code=413; break;}
  }
}
static Term bwf_receive_pack(Env e, IoWork* w) {
  Term r=w->code?io_fail(e,w->code,"Invalid or incomplete HTTP request"):io_done(e,io_str(e,w->data,w->size));
  free(w->data); return io_tup(e,io_hand(w->hand),r);
}
Term receive_run(Env e, Term* f, IoWork* w) {
  w->hand=io_hand_v(f[0]); w->word=(uint32_t)f[1]; w->made=(uint32_t)f[2];
  if(w->word>16777216) w->word=16777216;
  w->data=io_mem(malloc((size_t)w->word+16385));
  return io_work(w,bwf_receive_call,bwf_receive_pack);
}
static void __attribute__((constructor)) receive_use(void) {
#ifdef CID_UNIT
  io_eff(CID_RECEIVE, receive_run, 0);
#else
  io_eff(CID(receive), receive_run);
#endif
}
