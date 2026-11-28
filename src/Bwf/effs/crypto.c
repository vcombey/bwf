#include <dlfcn.h>
typedef struct {unsigned op; char *a,*b; uint64_t an,bn; char out[129];} BwfCrypto;
static void* bwf_crypto_lib;
static int (*bwf_scrypt)(const char*,size_t,const unsigned char*,size_t,uint64_t,uint64_t,uint64_t,uint64_t,unsigned char*,size_t);
static const void* (*bwf_sha256)(void);
static unsigned char* (*bwf_hmac)(const void*,const void*,int,const unsigned char*,size_t,unsigned char*,unsigned*);
static pthread_once_t bwf_crypto_once=PTHREAD_ONCE_INIT;
static void bwf_crypto_load(void) {
  const char* paths[]={getenv("BWF_LIBCRYPTO"),"/opt/homebrew/opt/openssl@3/lib/libcrypto.dylib","libcrypto.3.dylib","libcrypto.so.3"};
  for(size_t i=0;i<4 && !bwf_crypto_lib;i++) if(paths[i]) bwf_crypto_lib=dlopen(paths[i],RTLD_NOW|RTLD_LOCAL);
  if(!bwf_crypto_lib) return;
  *(void**)(&bwf_scrypt)=dlsym(bwf_crypto_lib,"EVP_PBE_scrypt");
  *(void**)(&bwf_sha256)=dlsym(bwf_crypto_lib,"EVP_sha256");
  *(void**)(&bwf_hmac)=dlsym(bwf_crypto_lib,"HMAC");
  if(!bwf_scrypt || !bwf_sha256 || !bwf_hmac) bwf_crypto_lib=NULL;
}
static void bwf_crypto_call(IoWork* w) {
  BwfCrypto* c=(BwfCrypto*)w->data;
  if(c->op==2) {
    // Compare every byte for equal-length tokens; no prefix-dependent exit.
    unsigned diff=(c->an!=c->bn); size_t n=c->an<c->bn?c->an:c->bn;
    for(size_t i=0;i<n;i++) diff|=(unsigned char)c->a[i]^(unsigned char)c->b[i];
    strcpy(c->out,diff?"0":"1"); return;
  }
  pthread_once(&bwf_crypto_once,bwf_crypto_load);
  if(!bwf_crypto_lib) {w->code=1;return;}
  unsigned char digest[64]; unsigned len=64;
  if(c->op==0) {
    if(c->an>4096 || c->bn<16 || c->bn>256 || !bwf_scrypt(c->a,c->an,(unsigned char*)c->b,c->bn,32768,8,1,67108864,digest,64)) {w->code=1;return;}
  } else if(c->op==1) {
    if(c->an>INT32_MAX || !bwf_hmac(bwf_sha256(),c->a,(int)c->an,(unsigned char*)c->b,c->bn,digest,&len)) {w->code=1;return;}
  } else {w->code=1;return;}
  for(unsigned i=0;i<len;i++) {c->out[i*2]="0123456789abcdef"[digest[i]>>4];c->out[i*2+1]="0123456789abcdef"[digest[i]&15];}
  c->out[len*2]=0;
}
static Term bwf_crypto_pack(Env e,IoWork* w) {
  BwfCrypto* c=(BwfCrypto*)w->data;
  Term out=w->code?io_fail(e,1,"Cryptographic operation failed"):io_done(e,io_str(e,c->out,strlen(c->out)));
  volatile char* a=c->a; for(size_t i=0;i<c->an;i++) a[i]=0;
  free(c->a); free(c->b); free(c); return out;
}
Term crypto_run(Env e,Term* f,IoWork* w) {
  BwfCrypto* c=io_mem(calloc(1,sizeof(*c)));c->op=(unsigned)f[0];
  c->a=io_cstr(e,f[1],&c->an);c->b=io_cstr(e,f[2],&c->bn);
  w->data=(char*)c;return io_work(w,bwf_crypto_call,bwf_crypto_pack);
}
static void __attribute__((constructor)) crypto_use(void) {
#ifdef CID_UNIT
  io_eff(CID_CRYPTO, crypto_run, 0);
#else
  io_eff(CID(crypto), crypto_run);
#endif
}
