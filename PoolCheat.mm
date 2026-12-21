#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <AdSupport/AdSupport.h>
#import <ReplayKit/ReplayKit.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <math.h>
#import <string.h>

#pragma mark - math

typedef struct { float x, y; } V2;
static inline V2 v2(float x, float y){V2 v={x,y};return v;}
static inline V2 add(V2 a,V2 b){return v2(a.x+b.x,a.y+b.y);}
static inline V2 sub(V2 a,V2 b){return v2(a.x-b.x,a.y-b.y);}
static inline V2 mul(V2 a,float s){return v2(a.x*s,a.y*s);}
static inline float dot(V2 a,V2 b){return a.x*b.x+a.y*b.y;}
static inline float len(V2 a){return sqrtf(dot(a,a));}
static inline V2 norm(V2 a){float l=len(a);return l>1e-6f?mul(a,1.f/l):v2(1,0);}
static inline float clampf(float v,float a,float b){return v<a?a:(v>b?b:v);}
static inline float rad(float d){return d*0.01745329252f;}

typedef NS_ENUM(int, Mode){ ModeUltraLegit, ModeLegit, ModeSemi, ModeBlatant };
typedef NS_ENUM(int, QMode){ QFixed, QSmart, QFarmer };
typedef struct { V2 pos, vel; float r; int num; bool alive, mine; } Ball;
typedef struct { Ball b[32]; int n; V2 pk[6]; float pkr, minX,minY,maxX,maxY,br,fr,rest; bool ok; } Table;
typedef struct { float score; V2 ghost, obj, cue; int ball, pocket; float power; } Shot;

static UIColor *ballColor(int n){
  static const uint32_t h[16]={0xFFFFFF,0xFFD400,0x1E56D6,0xD62B1E,0x6B2BD6,0xFF7A00,0x1E9E48,0x8E2B2B,
    0x101010,0xFFD400,0x1E56D6,0xD62B1E,0x6B2BD6,0xFF7A00,0x1E9E48,0x8E2B2B};
  uint32_t c=h[n<0?0:(n>15?15:n)];
  return [UIColor colorWithRed:((c>>16)&255)/255.0 green:((c>>8)&255)/255.0 blue:(c&255)/255.0 alpha:1];
}

#pragma mark - config

@interface Cfg : NSObject
+ (instancetype)s; - (void)load; - (BOOL)b:(NSString*)k d:(BOOL)d; - (float)f:(NSString*)k d:(float)d;
- (int)i:(NSString*)k d:(int)d; - (id)o:(NSString*)k d:(id)d; - (void)set:(id)v k:(NSString*)k;
@end
@implementation Cfg { NSMutableDictionary *_d; dispatch_queue_t _q; }
+ (instancetype)s { static Cfg *x; static dispatch_once_t o; dispatch_once(&o,^{x=[Cfg new];}); return x; }
- (id)init { if((self=[super init])){ _q=dispatch_queue_create("c",0); _d=[NSMutableDictionary new]; } return self; }
- (void)load { dispatch_sync(_q,^{ NSDictionary *s=[NSUserDefaults.standardUserDefaults dictionaryForKey:@"PC"];
  if(s)[_d addEntriesFromDictionary:s]; }); }
- (void)flush { dispatch_async(_q,^{ [NSUserDefaults.standardUserDefaults setObject:[_d copy] forKey:@"PC"]; }); }
- (id)o:(NSString*)k d:(id)d { __block id r; dispatch_sync(_q,^{ r=_d[k]?:d; }); return r; }
- (void)set:(id)v k:(NSString*)k { dispatch_sync(_q,^{ _d[k]=v?:NSNull.null; }); [self flush]; }
- (BOOL)b:(NSString*)k d:(BOOL)d { return [[self o:k d:@(d)] boolValue]; }
- (float)f:(NSString*)k d:(float)d { return [[self o:k d:@(d)] floatValue]; }
- (int)i:(NSString*)k d:(int)d { return [[self o:k d:@(d)] intValue]; }
@end
#define CFG [Cfg s]

#pragma mark - engine

typedef void *(*f_dget)(void); typedef void **(*f_dasm)(void*,size_t*);
typedef void *(*f_aimg)(void*); typedef void *(*f_cfn)(void*,const char*,const char*);
typedef void *(*f_cgm)(void*,const char*,int); typedef void **(*f_cgf)(void*,size_t*);
typedef const char *(*f_fgn)(void*); typedef size_t (*f_fgo)(void*);
typedef void *(*f_cgt)(void*); typedef void *(*f_rinv)(void*,void*,void**,void**);
typedef void *(*f_onew)(void*);

static struct { f_dget dget; f_dasm dasm; f_aimg aimg; f_cfn cfn; f_cgm cgm; f_cgf cgf;
  f_fgn fgn; f_fgo fgo; f_cgt cgt; f_rinv rinv; f_onew onew; bool ok; } IL;
static void *gBall; static void *gFind; static const char *kBalls[]={"Ball","CueBall","PoolBall",0};

static BOOL ilBind(void){
  if(IL.ok) return YES;
  void *h = dlopen("UnityFramework",RTLD_NOW) ?: RTLD_DEFAULT;
#define B(n,s) IL.n=(f_##n)dlsym(h,s)
  B(dget,"il2cpp_domain_get"); B(dasm,"il2cpp_domain_get_assemblies"); B(aimg,"il2cpp_assembly_get_image");
  B(cfn,"il2cpp_class_from_name"); B(cgm,"il2cpp_class_get_method_from_name"); B(cgf,"il2cpp_class_get_fields");
  B(fgn,"il2cpp_field_get_name"); B(fgo,"il2cpp_field_get_offset"); B(cgt,"il2cpp_class_get_type");
  B(rinv,"il2cpp_runtime_invoke"); B(onew,"il2cpp_object_new");
#undef B
  if(!IL.dget||!IL.cfn||!IL.rinv) return NO;
  IL.ok=YES;
  size_t n=0; void **a=IL.dasm(IL.dget(),&n);
  for(size_t i=0;i<n&&!gBall;i++){ void *im=IL.aimg(a[i]);
    for(int k=0;kBalls[k];k++){ void *c=IL.cfn(im,"Assembly-CSharp.dll",kBalls[k]); if(c){gBall=c;break;} } }
  void *oc=0;
  for(size_t i=0;i<n&&!oc;i++) oc=IL.cfn(IL.aimg(a[i]),"UnityEngine.CoreModule.dll","Object");
  if(oc) gFind=IL.cgm(oc,"FindObjectsOfType",1);
  return gBall&&gFind;
}

static void *fOff(void *cls,const char *const *names){
  size_t n=0; void **f=(void**)IL.cgf(cls,&n);
  for(size_t i=0;i<n;i++){ const char *nm=IL.fgn(f[i]);
    for(int k=0;names[k];k++) if(!strcmp(nm,names[k])) return (void*)IL.fgo(f[i]); }
  return 0;
}
static const char *kNum[]={"number","ballNumber","m_Number","num",0};
static const char *kMine[]={"isMine","mine","isPlayer","owned",0};

static Table snapshot(void){
  Table t={0};
  if(!ilBind()) return t;
  void *ex=0, *args[1]={IL.cgt(gBall)};
  void *arr=IL.rinv(0,gFind,args,&ex);
  if(!arr) return t;
  void **raw=(void**)arr; long n=(long)raw[3]; void **it=&raw[4];
  if(n>32) n=32;
  float mnx=1e9f,mny=1e9f,mxx=-1e9f,mxy=-1e9f; int c=0;
  for(long i=0;i<n;i++){
    void *o=it[i]; if(!o) continue;
    void *gm=IL.cgm(*(void**)o,"get_transform",0); if(!gm) continue;
    void *tr=IL.rinv(o,gm,0,&ex); if(!tr) continue;
    void *gp=IL.cgm(*(void**)tr,"get_position",0); if(!gp) continue;
    void *r=IL.rinv(tr,gp,0,&ex); if(!r) continue;
    struct {float x,y,z;} p; memcpy(&p,r,sizeof(p));
    Ball *b=&t.b[c]; b->pos=v2(p.x,p.y); b->vel=v2(0,0); b->alive=true; b->r=9;
    void *of=fOff(*(void**)o,kNum); b->num=of?*(int*)((char*)o+(long)of):-1;
    void *mo=fOff(*(void**)o,kMine); b->mine=mo?*(bool*)((char*)o+(long)mo):true;
    mnx=fminf(mnx,b->pos.x); mxx=fmaxf(mxx,b->pos.x);
    mny=fminf(mny,b->pos.y); mxy=fmaxf(mxy,b->pos.y);
    c++;
  }
  if(c<2) return t;
  t.n=c; t.minX=mnx-34; t.maxX=mxx+34; t.minY=mny-34; t.maxY=mxy+34;
  t.br=9; t.pkr=16.5f; t.fr=1.55f; t.rest=0.72f;
  V2 pks[6]={v2(t.minX,t.minY),v2((t.minX+t.maxX)/2,t.minY),v2(t.maxX,t.minY),
    v2(t.minX,t.maxY),v2((t.minX+t.maxX)/2,t.maxY),v2(t.maxX,t.maxY)};
  memcpy(t.pk,pks,sizeof(pks)); t.ok=true; return t;
}

static int cueIdx(Table *t){ for(int i=0;i<t->n;i++) if(t->b[i].num==0&&t->b[i].alive) return i; return -1; }

static void engineShoot(float pw){
  if(!ilBind()) return;
  void *ex=0; size_t n=0; void **a=IL.dasm(IL.dget(),&n);
  for(size_t i=0;i<n;i++){ void *im=IL.aimg(a[i]);
    for(int k=0;kBalls[k];k++){ void *c=IL.cfn(im,"Assembly-CSharp.dll",kBalls[k]); if(!c) continue;
      void *m=IL.cgm(c,"Shoot",2)?:IL.cgm(c,"Shoot",1)?:IL.cgm(c,"PlayShot",2);
      if(!m) continue; float f=pw,s=0; void *ar[2]={&f,&s}; IL.rinv(0,m,ar,&ex); return; } }
}

#pragma mark - predictor

static void stepSim(Table *t){
  for(int i=0;i<t->n;i++){ Ball *b=&t->b[i];
    if(!b->alive||(!b->vel.x&&!b->vel.y)) continue;
    b->pos=add(b->pos,mul(b->vel,1.f/240)); float d=expf(-t->fr/240); b->vel=mul(b->vel,d);
    if(len(b->vel)<8) b->vel=v2(0,0);
    if(b->pos.x-b->r<t->minX){b->pos.x=t->minX+b->r;b->vel.x*=-t->rest;}
    if(b->pos.x+b->r>t->maxX){b->pos.x=t->maxX-b->r;b->vel.x*=-t->rest;}
    if(b->pos.y-b->r<t->minY){b->pos.y=t->minY+b->r;b->vel.y*=-t->rest;}
    if(b->pos.y+b->r>t->maxY){b->pos.y=t->maxY-b->r;b->vel.y*=-t->rest;}
    for(int p=0;p<6;p++) if(len(sub(b->pos,t->pk[p]))<t->pkr){b->alive=false;b->vel=v2(0,0);break;} }
  for(int i=0;i<t->n;i++){ Ball *a=&t->b[i]; if(!a->alive) continue;
    for(int j=i+1;j<t->n;j++){ Ball *b=&t->b[j]; if(!b->alive) continue;
      V2 d=sub(b->pos,a->pos); float ds=len(d), mn=a->r+b->r;
      if(ds>mn||ds<1e-4f) continue;
      V2 nv=mul(d,1/ds); float ov=mn-ds;
      a->pos=sub(a->pos,mul(nv,ov*.5f)); b->pos=add(b->pos,mul(nv,ov*.5f));
      float rel=dot(sub(b->vel,a->vel),nv); if(rel>0) continue;
      float imp=-1.94f*rel*.5f;
      a->vel=sub(a->vel,mul(nv,imp)); b->vel=add(b->vel,mul(nv,imp)); } }
}

static void predict(Table *t, V2 dir, float pw, Shot *out){
  memset(out,0,sizeof(*out)); dir=norm(dir);
  int c=cueIdx(t); if(c<0){out->score=-1e9f;return;}
  float bt=1e9f; int hit=-1; V2 gh=v2(0,0);
  for(int i=0;i<t->n;i++){ if(i==c||!t->b[i].alive) continue;
    V2 m=sub(t->b[c].pos,t->b[i].pos); float R=t->b[c].r+t->b[i].r;
    float b=2*dot(dir,m), cc=dot(m,m)-R*R, dc=b*b-4*cc;
    if(dc<0) continue; float s=sqrtf(dc), t0=(-b-s)*.5f;
    if(t0<0) continue; if(t0<bt){bt=t0;hit=i;gh=add(t->b[c].pos,mul(dir,t0));} }
  if(hit<0){ out->ball=-1; out->score=-400; return; }
  V2 nv=norm(sub(t->b[hit].pos,gh)); float v=pw*1100.f;
  Table s=*t;
  s.b[c].pos=sub(gh,mul(dir,t->b[c].r));
  s.b[hit].vel=mul(nv,v*.96f);
  V2 perp=v2(-nv.y,nv.x);
  s.b[c].vel=add(mul(nv,dot(mul(dir,v),nv)*.04f),mul(perp,dot(mul(dir,v),perp)*.94f));
  int potted[32], pn=0;
  for(int k=0;k<420;k++){ stepSim(&s);
    bool any=false; for(int i=0;i<s.n;i++) if(s.b[i].alive&&(s.b[i].vel.x||s.b[i].vel.y)){any=true;break;}
    if(!any) break; }
  float sc=0; int scratch=0;
  for(int i=0;i<s.n;i++){ if(s.b[i].alive) continue;
    bool seen=false; for(int k=0;k<pn;k++) if(potted[k]==i) seen=true; if(seen) continue;
    if(s.b[i].num==0) scratch=1;
    else if(s.b[i].mine) sc+=1000-fabsf(s.b[i].num)*2; else sc-=380; }
  sc+=180.f/(1.f+bt/60.f); if(scratch) sc-=250;
  out->score=sc; out->ball=hit; out->obj=nv; out->ghost=gh; out->power=pw;
  for(int p=0;p<6;p++) if(len(sub(t->b[hit].pos,t->pk[p]))<t->pkr*2.4f) out->pocket=p;
}

static BOOL bestShot(Table *t, Shot *out, int deep){
  static const float pw[5]={.35f,.5f,.65f,.8f,.95f};
  int c=cueIdx(t); if(c<0) return NO;
  float best=-1e9f;
  for(int i=0;i<t->n;i++){ if(i==c||!t->b[i].alive) continue; if(deep>1&&!t->b[i].mine) continue;
    for(int p=0;p<6;p++){ V2 aim=sub(t->pk[p],t->b[i].pos);
      V2 d=sub(sub(t->b[i].pos,mul(norm(aim),t->b[i].r+t->br)),t->b[c].pos);
      for(int k=0;k<5;k++){ Shot s; predict(t,d,pw[k],&s);
        if(s.ball!=i) continue; if(s.score>best){best=s.score;*out=s;} if(!deep) break; } } }
  return best>-1e8f;
}

static int predictAll(Table *t, BOOL mineOnly, Shot *out, int max){
  int c=cueIdx(t), n=0; if(c<0) return 0;
  for(int i=0;i<t->n&&n<max;i++){ if(i==c||!t->b[i].alive) continue; if(mineOnly&&!t->b[i].mine) continue;
    float best=-1e9f; Shot bs;
    for(int p=0;p<6;p++){ V2 aim=sub(t->pk[p],t->b[i].pos);
      V2 d=sub(sub(t->b[i].pos,mul(norm(aim),t->b[i].r+t->br)),t->b[c].pos);
      Shot s; predict(t,d,.7f,&s); if(s.ball==i&&s.score>best){best=s.score;bs=s;} }
    if(best>-1e8f){ bs.ball=i; out[n++]=bs; } }
  return n;
}

#pragma mark - autoplay

@interface Auto : NSObject
+ (instancetype)s; - (void)tick; @end
@implementation Auto { BOOL _busy; }
+ (instancetype)s { static Auto *x; static dispatch_once_t o; dispatch_once(&o,^{x=[Auto new];}); return x; }
- (void)tick {
  if(_busy) return;
  if(!CFG.b(@"autoAim",YES)&&!CFG.b(@"autoPlay",YES)) return;
  Table t=snapshot(); if(!t.ok) return;
  _busy=YES;
  Shot s; BOOL f=bestShot(&t,&s,CFG.b(@"deepSearch",YES)?2:1);
  if(!f){_busy=NO;return;}
  Mode m=(Mode)CFG.i(@"mode",ModeSemi);
  float ae=0,dlo=.1f,dhi=.25f;
  switch(m){ case ModeUltraLegit:ae=.9f;dlo=2.4f;dhi=4.6f;break; case ModeLegit:ae=.45f;dlo=1.4f;dhi=3;break;
    case ModeSemi:ae=.15f;dlo=.6f;dhi=1.2f;break; default:ae=0;dlo=.1f;dhi=.25f;break; }
  if(CFG.b(@"shooker",NO)) ae+=CFG.f(@"shake",.35f);
  float j=((float)arc4random()/UINT32_MAX-.5f)*2*ae;
  V2 d=s.obj; float c=cosf(rad(j)), sn=sinf(rad(j));
  d=v2(d.x*c-d.y*sn,d.x*sn+d.y*c);
  if(CFG.b(@"autoPlay",YES)) usleep((useconds_t)((dlo+(dhi-dlo)*((float)arc4random()/UINT32_MAX))*1e6));
  engineShoot(clampf(s.power,0.3f,1));
  _busy=NO;
}
@end

#pragma mark - autoqueue

@interface Queue : NSObject
+ (instancetype)s; - (void)start; - (void)stop; - (BOOL)on; - (UILabel*)lbl; @end
@implementation Queue { dispatch_source_t _t; UILabel *_l; }
+ (instancetype)s { static Queue *x; static dispatch_once_t o; dispatch_once(&o,^{x=[Queue new];}); return x; }
- (id)init { if((self=[super init])){ _l=[UILabel new];
  _l.font=[UIFont monospacedSystemFontOfSize:10 weight:UIFontWeightMedium];
  _l.textColor=UIColor.whiteColor; _l.textAlignment=NSTextAlignmentRight; _l.hidden=YES; } return self; }
- (UILabel*)lbl { return _l; } - (BOOL)on { return _t!=nil; }
- (void)say:(NSString*)s { dispatch_async(dispatch_get_main_queue(),^{
  _l.text=s; _l.hidden=!CFG.b(@"showQStatus",YES); }); }
- (void)start { if(_t) return;
  _t=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,dispatch_get_global_queue(0,0));
  dispatch_source_set_timer(_t,DISPATCH_TIME_NOW,NSEC_PER_SEC,NSEC_PER_MSEC*300);
  __weak typeof(self) w=self; dispatch_source_set_event_handler(_t,^{[w tick];}); dispatch_resume(_t);
  [self say:@"waiting"]; }
- (void)stop { if(!_t) return; dispatch_source_cancel(_t); _t=nil; [self say:@"idle"]; }
- (void)tick {
  Table t=snapshot(); if(t.ok&&t.n>=3){ [self say:@"in match"]; return; }
  long long coins=CFG.i(@"coins",0); if(coins<=0){ [self say:@"set coins"]; return; }
  QMode m=(QMode)CFG.i(@"qmode",QSmart);
  long long lo=0,hi=coins;
  if(m==QFarmer){ long long tg=coins*CFG.i(@"fMin",25)/100; lo=tg/5; hi=coins*CFG.i(@"fMax",60)/100; }
  else if(m==QSmart){ lo=coins/20; hi=coins/4; }
  long long pick=0;
  for(long long buy=100;buy<=coins;buy*=2){
    if(m==QFixed){ if(buy<=coins) pick=buy; }
    else if(buy>=lo&&buy<=hi) pick=buy; }
  if(!pick){ [self say:@"too poor"]; return; }
  [self say:@"queueing"]; sleep(3);
}
@end

#pragma mark - privacy

@interface Priv : NSObject + (instancetype)s; - (void)install; @end
@implementation Priv
+ (instancetype)s { static Priv *x; static dispatch_once_t o; dispatch_once(&o,^{x=[Priv new];}); return x; }
+ (NSString*)spoof { NSString *v=[NSUserDefaults.standardUserDefaults stringForKey:@"pcSpoof"];
  if(!v){ v=NSUUID.UUID.UUIDString; [NSUserDefaults.standardUserDefaults setObject:v forKey:@"pcSpoof"]; } return v; }
- (void)install {
  Method m=class_getInstanceMethod(UIDevice.class,@selector(identifierForVendor));
  IMP o=method_getImplementation(m);
  method_setImplementation(m,imp_implementationWithBlock(^NSUUID*(id s){
    if(CFG.b(@"idfv",NO)) return [[NSUUID alloc] initWithUUIDString:[Priv spoof]];
    return ((NSUUID*(*)(id,SEL))o)(s,@selector(identifierForVendor)); }));

  Class a=NSClassFromString(@"ASIdentifierManager");
  if(a){ Method am=class_getInstanceMethod(a,@selector(advertisingIdentifier)); IMP ao=method_getImplementation(am);
    method_setImplementation(am,imp_implementationWithBlock(^NSUUID*(id s){
      if(CFG.b(@"idfv",NO)) return [[NSUUID alloc] initWithUUIDString:[Priv spoof]];
      return ((NSUUID*(*)(id,SEL))ao)(s,@selector(advertisingIdentifier)); })); }

  Method bm=class_getInstanceMethod(NSBundle.class,@selector(bundleIdentifier)); IMP bo=method_getImplementation(bm);
  method_setImplementation(bm,imp_implementationWithBlock(^NSString*(NSBundle*s){
    NSString *r=((NSString*(*)(id,SEL))bo)(s,@selector(bundleIdentifier));
    if(!CFG.b(@"bundleSpoof",NO)) return r;
    if([r isEqualToString:NSBundle.mainBundle.bundleIdentifier]) return [CFG o:@"spoofBundle" d:@"com.miniclip.8ballpoolmult"];
    return r; }));

  for(NSString *cn in @[@"GADInterstitial",@"GADInterstitialAd",@"GADBannerView",@"ISInterstitialAd"]){
    Class c=NSClassFromString(cn); if(!c) continue;
    for(NSString *sn in @[@"presentFromRootViewController:",@"loadRequest:",@"show:"]){
      SEL s=NSSelectorFromString(sn); Method mm=class_getInstanceMethod(c,s); if(!mm) continue;
      IMP oi=method_getImplementation(mm);
      method_setImplementation(mm,imp_implementationWithBlock(^void(id sl){
        if(CFG.b(@"blockAds",NO)) return; ((void(*)(id,SEL))oi)(sl,s); })); } }

  for(NSString *cn in @[@"Task",@"Appdome",@"Fusion"]){
    Class c=NSClassFromString(cn); if(!c) continue;
    unsigned int n=0; Method *ms=class_copyMethodList(c,&n);
    for(unsigned int i=0;i<n;i++){
      const char *rt=method_getTypeEncoding(ms[i]);
      if(!rt||(rt[0]!='c'&&rt[0]!='B')) continue;
      IMP oi=method_getImplementation(ms[i]);
      SEL sel=method_getName(ms[i]);
      method_setImplementation(ms[i],imp_implementationWithBlock(^BOOL(id sl){
        return CFG.b(@"appdome",NO)?YES:((BOOL(*)(id,SEL))oi)(sl,sel); })); }
    free(ms); }
}
@end

#pragma mark - guide overlay

@interface Guide : UIView
@property (nonatomic) BOOL showAll, enemyLines, breakPreview, highlights, pockets;
@property (nonatomic, copy) void (^tick)(Guide*);
@end
@implementation Guide
- (void)drawRect:(CGRect)r {
  CGContextRef g=UIGraphicsGetCurrentContext();
  if(self.tick) self.tick(self);
  Table t=snapshot(); if(!t.ok) return;
  CGRect b=self.bounds;
  float sx=b.size.width/(t.maxX-t.minX), sy=b.size.height/(t.maxY-t.minY);
  CGPoint (^P)(V2)=^CGPoint(V2 v){ return CGPointMake((v.x-t.minX)*sx,(v.y-t.minY)*sy); };

  if(self.pockets){ CGContextSetStrokeColorWithColor(g,[UIColor colorWithWhite:1 alpha:.45].CGColor);
    for(int i=0;i<6;i++){ CGRect pr=CGRectMake(0,0,t.pkr*2*sx,t.pkr*2*sy);
      pr.origin=CGPointMake(P(t.pk[i]).x-pr.size.width/2,P(t.pk[i]).y-pr.size.height/2);
      CGContextStrokeEllipseInRect(g,pr);} }

  if(self.showAll){
    Shot sh[16]; int n=predictAll(&t,!self.enemyLines,sh,16);
    for(int i=0;i<n;i++){ UIColor *c=ballColor(t.b[sh[i].ball].num);
      CGContextSetStrokeColorWithColor(g,[c colorWithAlphaComponent:.9].CGColor);
      CGContextSetLineWidth(g,1.5);
      CGContextMoveToPoint(g,P(sh[i].ghost));
      CGContextAddLineToPoint(g,P(add(sh[i].obj,mul(norm(sub(t.pk[sh[i].pocket],sh[i].obj)),900))));
      CGContextStrokePath(g);
      CGContextSetLineDash(g,0,(CGFloat[]){3,4},2);
      CGContextMoveToPoint(g,P(t.b[cueIdx(&t)].pos)); CGContextAddLineToPoint(g,P(sh[i].ghost));
      CGContextStrokePath(g); CGContextSetLineDash(g,0,NULL,0); } }

  if(self.highlights){ for(int i=0;i<t.n;i++){ if(!t.b[i].alive) continue;
      CGRect hr=CGRectMake(0,0,t.b[i].r*3*sx,t.b[i].r*3*sy);
      hr.origin=CGPointMake(P(t.b[i].pos).x-hr.size.width/2,P(t.b[i].pos).y-hr.size.height/2);
      CGContextSetStrokeColorWithColor(g,[ballColor(t.b[i].num) colorWithAlphaComponent:.85].CGColor);
      CGContextSetLineWidth(g,2); CGContextStrokeEllipseInRect(g,hr); } }
}
@end

#pragma mark - UI

@interface Menu : NSObject
+ (instancetype)s; - (void)install; @end
@implementation Menu { UIWindow *_w; UIView *_panel, *_bubble, *_guides; Guide *_gv; BOOL _open; }
+ (instancetype)s { static Menu *x; static dispatch_once_t o; dispatch_once(&o,^{x=[Menu new];}); return x; }

- (void)install {
  _w=[[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
  _w.windowLevel=UIWindowLevelAlert+1200; _w.backgroundColor=UIColor.clearColor;
  _w.rootViewController=[UIViewController new]; _w.hidden=NO;

  _guides=[[UIView alloc] initWithFrame:_w.bounds]; _guides.userInteractionEnabled=NO;
  _guides.backgroundColor=UIColor.clearColor;
  [_w addSubview:_guides];

  _gv=[[Guide alloc] initWithFrame:CGRectInset(_guides.bounds,14,14)];
  _gv.backgroundColor=UIColor.clearColor; _gv.userInteractionEnabled=NO;
  _gv.tick=^(Guide *v){ v.showAll=CFG.b(@"showPred",NO); v.enemyLines=CFG.b(@"enemyPred",NO);
    v.breakPreview=CFG.b(@"breakPreview",NO); v.highlights=CFG.b(@"highlights",NO);
    v.pockets=CFG.b(@"pockets",NO); };
  [_guides addSubview:_gv];
  CADisplayLink *dl=[CADisplayLink displayLinkWithTarget:_gv selector:@selector(setNeedsDisplay)];
  [dl addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];

  _bubble=[[UIView alloc] initWithFrame:CGRectMake(18,140,52,52)];
  _bubble.backgroundColor=[UIColor colorWithRed:.09 green:.42 blue:1 alpha:.92];
  _bubble.layer.cornerRadius=26; _bubble.layer.cornerCurve=kCACornerCurveContinuous;
  _bubble.layer.shadowColor=UIColor.blackColor.CGColor; _bubble.layer.shadowOpacity=.5;
  _bubble.layer.shadowRadius=8; _bubble.layer.shadowOffset=CGSizeMake(0,3);
  UILabel *ic=[UILabel new]; ic.text=@"8"; ic.textColor=UIColor.whiteColor;
  ic.font=[UIFont systemFontOfSize:24 weight:UIFontWeightBlack]; ic.textAlignment=NSTextAlignmentCenter;
  ic.frame=_bubble.bounds; [_bubble addSubview:ic];
  [_bubble addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(toggle)]];
  [_bubble addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pan:)]];
  [_w addSubview:_bubble];

  _panel=[[UIView alloc] initWithFrame:CGRectMake(12,60,340,520)];
  _panel.backgroundColor=[UIColor colorWithRed:.05 green:.06 blue:.09 alpha:.94];
  _panel.layer.cornerRadius=20; _panel.layer.cornerCurve=kCACornerCurveContinuous;
  _panel.layer.borderWidth=1; _panel.layer.borderColor=[UIColor colorWithWhite:1 alpha:.1].CGColor;
  _panel.hidden=YES; [_w addSubview:_panel];
  [self build];
}

- (void)toggle { _open=!_open; _panel.hidden=!_open;
  if(_open) _panel.frame=CGRectMake(12,60,MIN(340,_w.bounds.size.width-24),MIN(520,_w.bounds.size.height-100)); }

- (void)pan:(UIPanGestureRecognizer*)p {
  CGPoint d=[p translationInView:_w]; _bubble.center=CGPointMake(_bubble.center.x+d.x,_bubble.center.y+d.y);
  [p setTranslation:CGPointZero inView:_w]; }

- (void)hdr:(NSString*)t y:(CGFloat*)y {
  UILabel *l=[[UILabel alloc] initWithFrame:CGRectMake(16,*y,300,20)];
  l.text=t.uppercaseString; l.font=[UIFont systemFontOfSize:11 weight:UIFontWeightBold];
  l.textColor=[UIColor colorWithRed:.4 green:.65 blue:1 alpha:1]; *y+=24; [_panel addSubview:l]; }

- (void)row:(NSString*)t key:(NSString*)k y:(CGFloat*)y {
  UILabel *l=[[UILabel alloc] initWithFrame:CGRectMake(16,*y,240,30)];
  l.text=t; l.font=[UIFont systemFontOfSize:13]; l.textColor=UIColor.whiteColor; [_panel addSubview:l];
  UISwitch *s=[UISwitch new]; s.onTintColor=[UIColor colorWithRed:.09 green:.42 blue:1 alpha:1];
  s.on=CFG.b(k,NO); s.frame=CGRectMake(264,*y+2,51,31);
  [s addTarget:self action:@selector(sw:) forControlEvents:UIControlEventValueChanged];
  objc_setAssociatedObject(s,(__bridge const void*)@"k",k,OBJC_ASSOCIATION_RETAIN); [_panel addSubview:s]; *y+=38; }

- (void)sw:(UISwitch*)s { [CFG set:@(s.on) k:objc_getAssociatedObject(s,(__bridge const void*)@"k")]; }

- (void)seg:(NSArray*)items key:(NSString*)k y:(CGFloat*)y {
  UISegmentedControl *c=[[UISegmentedControl alloc] initWithItems:items];
  c.frame=CGRectMake(16,*y,308,30); c.selectedSegmentIndex=CFG.i(k,1);
  c.backgroundColor=[UIColor colorWithWhite:1 alpha:.06];
  objc_setAssociatedObject(c,(__bridge const void*)@"k",k,OBJC_ASSOCIATION_RETAIN);
  [c addTarget:self action:@selector(sg:) forControlEvents:UIControlEventValueChanged];
  [_panel addSubview:c]; *y+=38; }
- (void)sg:(UISegmentedControl*)c { [CFG set:@(c.selectedSegmentIndex) k:objc_getAssociatedObject(c,(__bridge const void*)@"k")]; }

- (void)build {
  CGFloat y=14;
  UILabel *t=[[UILabel alloc] initWithFrame:CGRectMake(16,y,300,26)];
  t.text=@"PoolCheat"; t.font=[UIFont systemFontOfSize:19 weight:UIFontWeightHeavy]; t.textColor=UIColor.whiteColor;
  [_panel addSubview:t]; y+=32;

  [self hdr:@"Prediction" y:&y];
  [self row:@"Show predictions" key:@"showPred" y:&y];
  [self row:@"Enemy prediction lines" key:@"enemyPred" y:&y];
  [self row:@"Opening break prediction" key:@"breakPred" y:&y];
  [self row:@"Break preview" key:@"breakPreview" y:&y];
  [self row:@"Ball highlights" key:@"highlights" y:&y];
  [self row:@"Pocket markers" key:@"pockets" y:&y];

  [self hdr:@"Auto play" y:&y];
  [self seg:@[@"Ultra legit",@"Legit",@"Semi",@"Blatant"] key:@"mode" y:&y];
  [self row:@"Auto aim" key:@"autoAim" y:&y];
  [self row:@"Auto play" key:@"autoPlay" y:&y];
  [self row:@"Shooker" key:@"shooker" y:&y];
  [self row:@"Deep search" key:@"deepSearch" y:&y];
  [self row:@"Smart break placement" key:@"smartBreak" y:&y];

  [self hdr:@"Auto queue" y:&y];
  [self seg:@[@"Fixed",@"Smart",@"Farmer"] key:@"qmode" y:&y];
  [self row:@"Auto queue" key:@"autoQueue" y:&y];
  [self row:@"Show status" key:@"showQStatus" y:&y];

  [self hdr:@"Privacy" y:&y];
  [self row:@"IDFV spoof" key:@"idfv" y:&y];
  [self row:@"Bundle ID spoof" key:@"bundleSpoof" y:&y];
  [self row:@"Hide from video" key:@"hideVideo" y:&y];
  [self row:@"Block ads" key:@"blockAds" y:&y];
  [self row:@"Appdome bypass" key:@"appdome" y:&y];

  UIScrollView *sv=[[UIScrollView alloc] initWithFrame:_panel.bounds];
  for(UIView *v in _panel.subviews) [sv addSubview:v];
  sv.contentSize=CGSizeMake(_panel.bounds.size.width,y+20);
  [_panel addSubview:sv];

  UILabel *q=[Queue s].lbl; q.frame=CGRectMake(_w.bounds.size.width-210,_w.bounds.size.height-30,200,16);
  [_w addSubview:q];

  [NSTimer scheduledTimerWithTimeInterval:.12 repeats:YES block:^(NSTimer *tm){
    if(!CFG.b(@"autoQueue",NO)&&[Queue s].on) [[Queue s] stop];
    if(CFG.b(@"autoQueue",NO)&&![Queue s].on) [[Queue s] start];
    [[Auto s] tick]; }];
}
@end

#pragma mark - entry

__attribute__((constructor)) static void pcInit(void) {
  dispatch_async(dispatch_get_main_queue(), ^{
    NSString *bid=NSBundle.mainBundle.bundleIdentifier?:@"";
    if(!([bid containsString:@"miniclip"]||[bid containsString:@"pool"])) return;
    [CFG load];
    [[Priv s] install];
    [[Menu s] install];
  });
}