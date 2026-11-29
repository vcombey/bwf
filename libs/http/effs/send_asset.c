#include <inttypes.h>
#include <strings.h>
#include <sys/stat.h>

static const char* bwf_asset_type(const char* path) {
  static const struct { const char* extension; const char* mime; } types[]={
    {".css","text/css; charset=utf-8"}, {".js","text/javascript; charset=utf-8"},
    {".mjs","text/javascript; charset=utf-8"}, {".json","application/json"},
    {".txt","text/plain; charset=utf-8"}, {".html","text/html; charset=utf-8"},
    {".svg","image/svg+xml"}, {".png","image/png"}, {".jpg","image/jpeg"},
    {".jpeg","image/jpeg"}, {".gif","image/gif"}, {".webp","image/webp"},
    {".avif","image/avif"}, {".ico","image/x-icon"}, {".pdf","application/pdf"},
    {".woff","font/woff"}, {".woff2","font/woff2"}, {".ttf","font/ttf"},
    {".otf","font/otf"}, {".mp3","audio/mpeg"}, {".mp4","video/mp4"},
    {".webm","video/webm"}, {".wasm","application/wasm"}
  };
  const char* extension=strrchr(path,'.');
  if (extension)
    for (size_t i=0; i<sizeof(types)/sizeof(types[0]); i++)
      if (!strcasecmp(extension,types[i].extension)) return types[i].mime;
  return "application/octet-stream";
}

static int bwf_asset_open(char* path) {
  if (strncmp(path,"/static/",8)!=0) return -1;
  char* component=path+8;
  for (const unsigned char* byte=(const unsigned char*)component; *byte; byte++)
    if (*byte<32 || *byte==127 || *byte=='\\') return -1;

  int dir=open("static",O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
  while (dir>=0) {
    if (!*component || *component=='.') {
      close(dir);
      return -1;
    }
    char* separator=strchr(component,'/');
    if (separator) *separator='\0';
    // Walk from the open directory so symlinks and concurrent renames cannot escape it.
    int next=openat(dir,component,O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC|(separator?O_DIRECTORY:0));
    close(dir);
    if (!separator) return next;
    component=separator+1;
    dir=next;
  }
  return -1;
}

static int bwf_asset_write(int socket, const char* data, size_t size, uint64_t deadline) {
  while (size) {
    uint64_t now=io_tick();
    if (now>=deadline) return 0;
    ssize_t sent=send(socket,data,size,0);
    if (sent>0) {
      data+=sent;
      size-=(size_t)sent;
      continue;
    }
    if (sent<0 && errno==EINTR) continue;
    if (sent>=0 || (errno!=EAGAIN && errno!=EWOULDBLOCK)) return 0;
    struct pollfd ready={.fd=socket,.events=POLLOUT};
    int status=poll(&ready,1,(int)((deadline-now)/1000000+1));
    if (status<=0 && !(status<0 && errno==EINTR)) return 0;
  }
  return 1;
}

static void bwf_asset_call(IoWork* w) {
  int socket=(int)w->hand;
  uint64_t deadline=io_tick()+10000000000ull;
  if (w->word==2) {
    const char response[]="HTTP/1.1 405 Method Not Allowed\r\nAllow: GET, HEAD\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
    bwf_asset_write(socket,response,sizeof(response)-1,deadline);
    return;
  }
  const char* mime=bwf_asset_type(w->data);
  int file=bwf_asset_open(w->data);
  struct stat info;
  if (file<0 || fstat(file,&info)!=0 || !S_ISREG(info.st_mode) || info.st_size<0) {
    if (file>=0) close(file);
    const char response[]="HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
    bwf_asset_write(socket,response,sizeof(response)-1,deadline);
    return;
  }
  char header[256];
  int len=snprintf(header,sizeof(header),
    "HTTP/1.1 200 OK\r\nContent-Type: %s\r\nContent-Length: %" PRIuMAX
    "\r\nCache-Control: max-age=0\r\nX-Content-Type-Options: nosniff\r\nConnection: close\r\n\r\n",
    mime,(uintmax_t)info.st_size);
  if (bwf_asset_write(socket,header,(size_t)len,deadline) && w->word==0) {
    uintmax_t left=(uintmax_t)info.st_size;
    char buffer[32768];
    while (left) {
      ssize_t got=read(file,buffer,left<sizeof(buffer)?(size_t)left:sizeof(buffer));
      if (got<0 && errno==EINTR) continue;
      if (got<=0 || !bwf_asset_write(socket,buffer,(size_t)got,deadline)) break;
      left-=(uintmax_t)got;
    }
  }
  close(file);
}

static Term bwf_asset_pack(Env e, IoWork* w) {
  (void)e;
  free(w->data);
  return io_hand(w->hand);
}

Term send_asset_run(Env e, Term* f, IoWork* w) {
  uint64_t len, method_len;
  w->hand=io_hand_v(f[0]);
  w->data=io_cstr(e,f[1],&len);
  char* method=io_cstr(e,f[2],&method_len);
  w->word=!strcmp(method,"GET")?0:!strcmp(method,"HEAD")?1:2;
  free(method);
  if (io_nul(w->data,len)) w->data[0]='\0';
  return io_work(w,bwf_asset_call,bwf_asset_pack);
}

static void __attribute__((constructor)) send_asset_use(void) {
#ifdef CID_UNIT
  io_eff(CID_SEND_ASSET, send_asset_run, 0);
#else
  io_eff(CID(send_asset), send_asset_run);
#endif
}
