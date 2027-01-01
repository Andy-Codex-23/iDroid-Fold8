// SPDX-License-Identifier: GPL-3.0-or-later
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdarg.h>

typedef struct { double width, height; } DuoSize;
typedef struct { double x, y, w, h; } Box;
typedef struct { double t, l, b, r; } Insets;
#define SEND(T, ...) ((T(*)(id,SEL,##__VA_ARGS__))objc_msgSend)
static const char *path;
static char seen[256][768];
static unsigned nseen;
static id (*initOriginal)(id,SEL,unsigned long,unsigned long);
static id (*layoutOriginal)(id,SEL,id);

static void record(const char *fmt, ...) {
    char line[768];
    va_list ap; va_start(ap,fmt); vsnprintf(line,sizeof line,fmt,ap); va_end(ap);
    for (unsigned i=0;i<nseen;++i) if (!strcmp(seen[i],line)) return;
    if (nseen >= 256) return;
    snprintf(seen[nseen++],sizeof seen[0],"%s",line);
    FILE *f=fopen(path,"a+");
    if (!f) { fprintf(stderr,"Duo layout probe: %s\n",line); return; }
    if (!fseek(f,0,SEEK_END) && ftell(f)<98304) { fprintf(f,"%s\n",line); fflush(f); }
    fclose(f);
}
static Method checked(id obj,const char *name,const char *encoding) {
    if (!obj) return NULL;
    Method m=class_getInstanceMethod(object_getClass(obj),sel_registerName(name));
    return m && !strcmp(method_getTypeEncoding(m),encoding) ? m : NULL;
}
static id object(id obj,const char *name) {
    return checked(obj,name,"@16@0:8") ? SEND(id)(obj,sel_registerName(name)) : nil;
}
static double number(id obj,const char *name) {
    return checked(obj,name,"d16@0:8") ? SEND(double)(obj,sel_registerName(name)) : -1;
}
static long count(id obj,const char *name) {
    return checked(obj,name,"Q16@0:8") ? (long)SEND(unsigned long)(obj,sel_registerName(name)) : -1;
}
static DuoSize size(id obj,const char *name) {
    return checked(obj,name,"{CGSize=dd}16@0:8") ? SEND(DuoSize)(obj,sel_registerName(name)) : (DuoSize){-1,-1};
}
static Insets inset(id obj,const char *name) {
    return checked(obj,name,"{UIEdgeInsets=dddd}16@0:8") ? SEND(Insets)(obj,sel_registerName(name)) : (Insets){-1,-1,-1,-1};
}
static Box bounds(id obj,const char *name) {
    return checked(obj,name,"{CGRect={CGPoint=dd}{CGSize=dd}}16@0:8") ? SEND(Box)(obj,sel_registerName(name)) : (Box){-1,-1,-1,-1};
}
static const char *locationName(id loc);
// Native-only, SpringBoard-local correction. Keep stock behavior untouched.
static BOOL nativeFix;
static Box (*originalScreenBounds)(id,SEL);
static __thread BOOL readingNativeBounds;

static Box correctedScreenBounds(id self, SEL cmd) {
    Box b=originalScreenBounds(self,cmd);
    if (readingNativeBounds || !(b.w>0 && b.h>0)) return b;
    readingNativeBounds=YES;
    Box n=bounds(self,"nativeBounds");
    double s=number(self,"scale");
    readingNativeBounds=NO;
    // Only the specifically observed Fold8 inner display, never arbitrary screens.
    if (s!=3.0 || !((n.w==1848 && n.h==2448) || (n.w==2448 && n.h==1848))) return b;
    // Do not override unknown coordinate spaces; only repair the observed stale pair.
    if (b.w==669 && b.h==951) { b.w=616; b.h=816; }
    else if (b.w==951 && b.h==669) { b.w=816; b.h=616; }
    return b;
}

static void installNativeScreenFix(void) {
    Class screen=NSClassFromString(@"UIScreen");
    Method m=class_getInstanceMethod(screen,sel_registerName("bounds"));
    if (m && !strcmp(method_getTypeEncoding(m),"{CGRect={CGPoint=dd}{CGSize=dd}}16@0:8")) {
        originalScreenBounds=(void*)method_setImplementation(m,(IMP)correctedScreenBounds);
        record("native screen bounds correction installed");
    } else record("native screen bounds ABI unavailable");
}

static BOOL matchesFullSize(DuoSize p, long type) {
    return (type==4 && p.width==320 && p.height==693)
        || (type==31 && p.width==466 && p.height==678)
        || (type==32 && p.width==669 && p.height==951);
}

static id correctedLayout(id provider,id layout,id loc) {
    if (!nativeFix || !layout) return layout;
    long type=count(provider,"screenType");
    id c=object(layout,"layoutConfiguration");
    if (!c) return layout;
    DuoSize p=size(c,"portraitListSizeForIconSpacingCalculation");
    if (!matchesFullSize(p,type)) return layout; // local folders/widgets keep their own sizes
    const char *name=locationName(loc);
    BOOL root=!strcmp(name,"SBIconLocationRoot"), dock=!strcmp(name,"SBIconLocationDock");
    BOOL today=!strcmp(name,"SBIconLocationTodayView"), library=!strcmp(name,"SBIconLocationAppLibrary");
    if (!(root || dock || today || library)) return layout;
    DuoSize target=type==32 ? (DuoSize){616,816} : (DuoSize){416,1972.0/3.0};
    id copy=object(c,"copy");
    if (!copy || copy==c) { [copy release]; return layout; }
    SEL setSize=sel_registerName("setPortraitListSizeForIconSpacingCalculation:");
    SEL setInsets=sel_registerName("setPortraitLayoutInsets:");
    if (!checked(copy,"setPortraitListSizeForIconSpacingCalculation:","v32@0:8{CGSize=dd}16")
        || !checked(copy,"setPortraitLayoutInsets:","v48@0:8{UIEdgeInsets=dddd}16")) {
        [copy release]; record("native layout setter ABI unavailable type=%ld",type); return layout;
    }
    Insets i=inset(copy,"portraitLayoutInsets");
    if (i.t<0 || i.l<0 || i.b<0 || i.r<0) { [copy release]; return layout; }
    // Preserve vertical safe-area/Dock allocation proportionally. Keep icon count unchanged.
    i.t=__builtin_round(i.t*target.height/p.height*3)/3;
    i.b=__builtin_round(i.b*target.height/p.height*3)/3;
    i.l=__builtin_round(i.l*target.width/p.width*3)/3;
    i.r=__builtin_round(i.r*target.width/p.width*3)/3;
    // Inner stock uses narrow, phone-like columns. Initial native spacing test: 40 pt.
    if (type==32) i.l=i.r=40;
    if (!(i.l+i.r<target.width && i.t+i.b<target.height)) { [copy release]; return layout; }
    SEND(void,DuoSize)(copy,setSize,target);
    SEND(void,Insets)(copy,setInsets,i);
    Class cls=object_getClass(layout);
    Method init=class_getInstanceMethod(cls,sel_registerName("initWithLayoutConfiguration:"));
    if (!init || strcmp(method_getTypeEncoding(init),"@24@0:8@16")) { [copy release]; return layout; }
    id made=SEND(id,id)([cls alloc],sel_registerName("initWithLayoutConfiguration:"),copy);
    [copy release];
    if (!made) return layout;
    record("native portrait layout corrected type=%ld location=%s size=%.3fx%.3f",type,name,target.width,target.height);
    return [made autorelease];
}

static void screens(void) {
    id cls=(id)NSClassFromString(@"UIScreen");
    id main=object(cls,"mainScreen"), all=object(cls,"screens");
    Box b=bounds(main,"bounds"), n=bounds(main,"nativeBounds");
    record("main bounds=%.3fx%.3f native=%.0fx%.0f scale=%.6f nativeScale=%.6f",
      b.w,b.h,n.w,n.h,number(main,"scale"),number(main,"nativeScale"));
    if ([all isKindOfClass:[NSArray class]]) {
        unsigned i=0;
        for (id screen in all) {
            if (i>=4) break;
            Box x=bounds(screen,"bounds"), y=bounds(screen,"nativeBounds");
            record("screen[%u] bounds=%.3fx%.3f native=%.0fx%.0f scale=%.6f main=%d",
              i++,x.w,x.h,y.w,y.h,number(screen,"scale"),screen==main);
        }
    }
}
static const char *locationName(id loc) {
    static const char *const names[]={"SBIconLocationRoot","SBIconLocationDock","SBIconLocationFloatingDock",
      "SBIconLocationFolder","SBIconLocationAppLibrary","SBIconLocationTodayView"};
    for (unsigned i=0;i<sizeof names/sizeof *names;++i) {
        id *ptr=dlsym(RTLD_DEFAULT,names[i]);
        if (ptr && *ptr==loc) return names[i];
    }
    return "other";
}
static void configRecord(id self,id layout,id location) {
    id c=object(layout,"layoutConfiguration"), root=object(c,"rootFolderVisualConfiguration");
    if (!c) { record("layout type=%ld location=%s noConfiguration",count(self,"screenType"),locationName(location)); return; }
    long type=count(self,"screenType"), options=count(self,"layoutOptions");
    DuoSize p=size(c,"portraitListSizeForIconSpacingCalculation"), l=size(c,"landscapeListSizeForIconSpacingCalculation");
    Insets i=inset(c,"portraitLayoutInsets"), j=inset(c,"landscapeLayoutInsets"), w=inset(c,"portraitAdditionalWidgetLayoutInsets");
    Insets d=inset(root,"dockListViewInsets"), bg=inset(root,"dockBackgroundViewInsets");
    record("layout type=%ld options=%ld location=%s rows=%ld cols=%ld lrows=%ld lcols=%ld portrait=%.3fx%.3f landscape=%.3fx%.3f",
      type,options,locationName(location),count(c,"numberOfPortraitRows"),count(c,"numberOfPortraitColumns"),
      count(c,"numberOfLandscapeRows"),count(c,"numberOfLandscapeColumns"),p.width,p.height,l.width,l.height);
    record("insets type=%ld location=%s portrait=%.3f,%.3f,%.3f,%.3f landscape=%.3f,%.3f,%.3f,%.3f widget=%.3f,%.3f,%.3f,%.3f",
      type,locationName(location),i.t,i.l,i.b,i.r,j.t,j.l,j.b,j.r,w.t,w.l,w.b,w.r);
    record("dock type=%ld location=%s height=%.3f list=%.3f,%.3f,%.3f,%.3f background=%.3f,%.3f,%.3f,%.3f",
      type,locationName(location),number(root,"dockViewHeight"),d.t,d.l,d.b,d.r,bg.t,bg.l,bg.b,bg.r);
}
static id initHere(id self,SEL cmd,unsigned long type,unsigned long options) {
    @try { record("provider input type=%lu options=%lu",type,options); screens(); } @catch(NSException *e) { record("screen probe exception"); }
    return initOriginal(self,cmd,type,options);
}
static id layoutHere(id self,SEL cmd,id loc) {
    id layout=layoutOriginal(self,cmd,loc);
    @try { screens(); layout=correctedLayout(self,layout,loc); configRecord(self,layout,loc); } @catch(NSException *e) { record("layout probe or native correction exception"); }
    return layout;
}
__attribute__((constructor)) static void installDuoProbe(void) {
    const char *mode=getenv("IDROID_DUO_LAYOUT_PROBE");
    if (!mode || (strcmp(mode,"native") && strcmp(mode,"stock"))) return;
    path=!strcmp(mode,"native") ? "/private/var/mobile/Library/idroid-duo-layout-native.txt" : "/private/var/mobile/Library/idroid-duo-layout-stock.txt";
    @autoreleasepool {
        nativeFix=!strcmp(mode,"native");
        record("Duo layout probe v2 mode=%s; missing numeric fields=-1; native correction experimental",mode);
        if (nativeFix) installNativeScreenFix();
        Class provider=NSClassFromString(@"SBHDefaultIconListLayoutProvider");
        Method init=class_getInstanceMethod(provider,sel_registerName("initWithScreenType:layoutOptions:"));
        Method make=class_getInstanceMethod(provider,sel_registerName("makeLayoutForIconLocation:"));
        if (!init || !make || strcmp(method_getTypeEncoding(init),"@32@0:8Q16Q24") ||
                strcmp(method_getTypeEncoding(make),"@24@0:8@16")) { record("provider ABI unavailable"); return; }
        initOriginal=(void*)method_setImplementation(init,(IMP)initHere);
        layoutOriginal=(void*)method_setImplementation(make,(IMP)layoutHere);
        record("provider probes installed; original methods preserved");
    }
}
