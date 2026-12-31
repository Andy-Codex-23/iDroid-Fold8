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
    @try { screens(); configRecord(self,layout,loc); } @catch(NSException *e) { record("layout probe exception"); }
    return layout;
}
__attribute__((constructor)) static void installDuoProbe(void) {
    const char *mode=getenv("IDROID_DUO_LAYOUT_PROBE");
    if (!mode || (strcmp(mode,"native") && strcmp(mode,"stock"))) return;
    path=!strcmp(mode,"native") ? "/private/var/mobile/Library/idroid-duo-layout-native.txt" : "/private/var/mobile/Library/idroid-duo-layout-stock.txt";
    @autoreleasepool {
        record("Duo layout probe v1 mode=%s; missing numeric fields=-1",mode);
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
