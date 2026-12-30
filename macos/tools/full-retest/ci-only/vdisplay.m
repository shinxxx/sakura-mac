// 仮想の画面を 1 つ足して、指定した秒数だけ残す（GitHub の使い捨ての Mac だけで使う。非公開の API）
//   vdisplay <幅> <高さ> <1 か 2（倍率）> <秒> [x y]   … 画面の番号と、画面の一覧を書く
//   vdisplay mode <幅> <高さ>                          … 主の画面の解像度を変えて終わる（変えたプロセスでは、その後に足した画面が見えなくなるので、別のプロセスでする）
#import <AppKit/AppKit.h>
@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(unsigned)w height:(unsigned)h refreshRate:(double)r;
@end
@interface CGVirtualDisplaySettings : NSObject
@property(retain) NSArray *modes; @property unsigned hiDPI;
@end
@interface CGVirtualDisplayDescriptor : NSObject
@property(retain) dispatch_queue_t queue; @property(retain) NSString *name; @property unsigned maxPixelsWide; @property unsigned maxPixelsHigh; @property CGSize sizeInMillimeters; @property unsigned vendorID; @property unsigned productID; @property unsigned serialNum; @property CGPoint redPrimary; @property CGPoint greenPrimary; @property CGPoint bluePrimary; @property CGPoint whitePoint; @property(copy) void (^terminationHandler)(id, id);
@end
@interface CGVirtualDisplay : NSObject
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)d;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)s;
@property(readonly) unsigned displayID;
@end
static void list(const char *what) { uint32_t n = 0; CGDirectDisplayID ids[16]; CGGetOnlineDisplayList(16, ids, &n); printf("%s：画面 %u 個", what, n); for (uint32_t i = 0; i < n; i++) { CGRect b = CGDisplayBounds(ids[i]); CGDisplayModeRef m = CGDisplayCopyDisplayMode(ids[i]); printf("  [%u] %.0f,%.0f %.0f×%.0f px %zu", ids[i], b.origin.x, b.origin.y, b.size.width, b.size.height, m ? CGDisplayModeGetPixelWidth(m) : 0); if (m) CFRelease(m); } printf("\n"); fflush(stdout); }
int main(int c, char **v) { @autoreleasepool {
    if (c > 3 && !strcmp(v[1], "mode")) {
        size_t w = atoi(v[2]), h = atoi(v[3]); int r = -1; CGDirectDisplayID d = CGMainDisplayID(); CFArrayRef all = CGDisplayCopyAllDisplayModes(d, NULL);
        for (CFIndex i = 0; i < CFArrayGetCount(all) && r < 0; i++) {
            CGDisplayModeRef m = (CGDisplayModeRef)CFArrayGetValueAtIndex(all, i); if (CGDisplayModeGetWidth(m) != w || CGDisplayModeGetHeight(m) != h || CGDisplayModeGetPixelWidth(m) != w || !CGDisplayModeIsUsableForDesktopGUI(m)) continue;
            CGDisplayConfigRef g; CGBeginDisplayConfiguration(&g); CGConfigureDisplayWithDisplayMode(g, d, m, NULL); r = CGCompleteDisplayConfiguration(g, kCGConfigureForSession); }
        printf("解像度 %zu×%zu：%d\n", w, h, r); return r; }
    unsigned w = c > 1 ? atoi(v[1]) : 1600, h = c > 2 ? atoi(v[2]) : 900, k = c > 3 ? atoi(v[3]) : 1; double sec = c > 4 ? atof(v[4]) : 10; list("はじめ");
    Class D = NSClassFromString(@"CGVirtualDisplayDescriptor"), V = NSClassFromString(@"CGVirtualDisplay"), T = NSClassFromString(@"CGVirtualDisplaySettings"), M = NSClassFromString(@"CGVirtualDisplayMode");
    if (!D || !V || !T || !M) { printf("クラスがない %p %p %p %p\n", D, V, T, M); return 2; }
    CGVirtualDisplayDescriptor *d = [[D alloc] init]; d.queue = dispatch_get_global_queue(0, 0); d.name = @"Test Display"; d.maxPixelsWide = w * k; d.maxPixelsHigh = h * k; d.sizeInMillimeters = CGSizeMake(w * 0.25, h * 0.25); d.vendorID = 0x1234; d.productID = 0x5678; d.serialNum = 1; d.terminationHandler = ^(id a, id b) { printf("終わり\n"); };
    CGVirtualDisplay *x = [[V alloc] initWithDescriptor:d]; if (!x) { printf("作れない\n"); return 3; }
    CGVirtualDisplaySettings *s = [[T alloc] init]; s.hiDPI = k == 2; s.modes = @[[[M alloc] initWithWidth:w height:h refreshRate:60]]; BOOL ok = [x applySettings:s]; printf("番号 %u、設定 %d\n", x.displayID, ok);
    for (int i = 0; i < 20; i++) { [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.25]]; if (CGDisplayIsOnline(x.displayID)) break; }
    if (c > 6) { CGDisplayConfigRef cfg; CGBeginDisplayConfiguration(&cfg); CGConfigureDisplayOrigin(cfg, x.displayID, atoi(v[5]), atoi(v[6])); printf("並べ方 %d\n", CGCompleteDisplayConfiguration(cfg, kCGConfigureForSession)); }
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1]]; list("足した後"); printf("ready %u\n", x.displayID); fflush(stdout);
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:sec]; while (end.timeIntervalSinceNow > 0) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
    x = nil; } sleep(2); list("外した後"); return 0; }
