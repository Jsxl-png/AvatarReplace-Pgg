#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <ImageIO/ImageIO.h>
#import <objc/runtime.h>
#import <math.h>

static NSString *const PggPrefsPath = @"/var/mobile/Library/Preferences/com.pgg.avatarreplace.plist";
static CFStringRef const PggChangedNotification = CFSTR("com.pgg.avatarreplace/preferences.changed");
static const NSUInteger PggMaxInputBytes = 64 * 1024 * 1024;
static const NSUInteger PggMaxGIFFrames = 100;
static const CGFloat PggMaxThumbnailSide = 256.0;
static char PggRuntimeStateKey;
static NSDictionary *PggCachedConfig;
@class PggAvatarRuntime;
static void PggConfigChanged(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo);

static NSDictionary *PggReadConfig(void) {
    @synchronized (PggPrefsPath) {
        if (!PggCachedConfig) {
            NSDictionary *value = [NSDictionary dictionaryWithContentsOfFile:PggPrefsPath];
            PggCachedConfig = [value isKindOfClass:NSDictionary.class] ? [value copy] : @{};
        }
        return PggCachedConfig;
    }
}
static void PggInvalidateConfig(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{ @synchronized (PggPrefsPath) { PggCachedConfig = nil; } });
}
static BOOL PggIsEnabled(NSDictionary *config) { return [config[@"Enabled"] respondsToSelector:@selector(boolValue)] && [config[@"Enabled"] boolValue]; }
static NSString *PggString(id value) { return [value isKindOfClass:NSString.class] ? value : @""; }
static BOOL PggFileIsUsable(NSString *path) {
    if (![path isKindOfClass:NSString.class] || path.length == 0 || ![path isAbsolutePath]) return NO;
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:nil];
    NSNumber *size = attrs[NSFileSize];
    return [attrs[NSFileType] isEqual:NSFileTypeRegular] && size && size.unsignedLongLongValue > 0 && size.unsignedLongLongValue <= PggMaxInputBytes;
}
static UIImage *PggLoadThumbnail(NSString *path) {
    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], NULL);
    if (!source || CGImageSourceGetCount(source) == 0) { if (source) CFRelease(source); return nil; }
    CGImageRef image = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)@{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,(id)kCGImageSourceThumbnailMaxPixelSize:@((NSInteger)PggMaxThumbnailSide),(id)kCGImageSourceShouldCacheImmediately:@YES});
    CFRelease(source);
    if (!image) return nil;
    UIImage *result = [UIImage imageWithCGImage:image scale:1 orientation:UIImageOrientationUp];
    CGImageRelease(image);
    return result;
}
static NSTimeInterval PggGIFDelay(NSDictionary *properties) {
    NSDictionary *gif = properties[(NSString *)kCGImagePropertyGIFDictionary];
    NSNumber *delay = gif[(NSString *)kCGImagePropertyGIFUnclampedDelayTime] ?: gif[(NSString *)kCGImagePropertyGIFDelayTime];
    double value = delay.doubleValue;
    return isfinite(value) && value >= 0.02 && value <= 10.0 ? value : 0.1;
}

@interface PggAvatarRuntime : NSObject
@property(nonatomic, weak) UIImageView *view;
@property(nonatomic, strong) UIImage *originalImage;
@property(nonatomic, strong) dispatch_source_t timer;
@property(nonatomic, strong) dispatch_queue_t decodeQueue;
@property(nonatomic, strong) AVPlayer *player;
@property(nonatomic, strong) AVPlayerLayer *playerLayer;
@property(nonatomic, strong) id endObserver;
@property(nonatomic, strong) id failureObserver;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) NSUInteger gifIndex;
@property(nonatomic) NSUInteger gifCount;
@property(nonatomic) BOOL attached;
@property(nonatomic) BOOL hasOriginal;
@property(nonatomic, copy) NSString *configurationToken;
- (instancetype)initWithView:(UIImageView *)view;
- (void)refresh;
- (void)pause;
- (void)restore;
@end

static void PggConfigChanged(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    PggAvatarRuntime *runtime = (__bridge PggAvatarRuntime *)observer;
    dispatch_async(dispatch_get_main_queue(), ^{
        @synchronized (PggPrefsPath) { PggCachedConfig = nil; }
        [runtime refresh];
    });
}

@implementation PggAvatarRuntime
- (instancetype)initWithView:(UIImageView *)view {
    if ((self = [super init])) {
        _view = view; _originalImage = view.image; _hasOriginal = YES;
        _decodeQueue = dispatch_queue_create("com.pgg.avatarreplace.decode", DISPATCH_QUEUE_SERIAL);
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(lifecycleChanged:) name:UIApplicationDidEnterBackgroundNotification object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(lifecycleChanged:) name:UIApplicationWillEnterForegroundNotification object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(lifecycleChanged:) name:UIApplicationDidBecomeActiveNotification object:nil];
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), (__bridge const void *)self, PggConfigChanged, PggChangedNotification, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    }
    return self;
}
- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    CFNotificationCenterRemoveObserver(CFNotificationCenterGetDarwinNotifyCenter(), (__bridge const void *)self, PggChangedNotification, NULL);
    if (_endObserver) [[NSNotificationCenter defaultCenter] removeObserver:_endObserver];
    if (_failureObserver) [[NSNotificationCenter defaultCenter] removeObserver:_failureObserver];
    if (_timer) dispatch_source_cancel(_timer);
}
- (void)lifecycleChanged:(NSNotification *)note { dispatch_async(dispatch_get_main_queue(), ^{ [self refresh]; }); }
- (BOOL)canRun {
    UIImageView *view = self.view;
    if (!view || !view.window || view.window.windowScene.activationState != UISceneActivationStateForegroundActive || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return NO;
    CGRect rect = [view convertRect:view.bounds toView:view.window];
    if (CGRectIsEmpty(rect) || !CGRectIntersectsRect(rect, view.window.bounds)) return NO;
    for (UIView *ancestor=view; ancestor; ancestor=ancestor.superview) if (ancestor.hidden || ancestor.alpha < 0.01) return NO;
    return YES;
}
- (void)stopPlayback {
    if (self.timer) { dispatch_source_cancel(self.timer); self.timer = nil; }
    [self.player pause];
    [self.playerLayer removeFromSuperlayer]; self.playerLayer = nil;
    if (self.endObserver) { [[NSNotificationCenter defaultCenter] removeObserver:self.endObserver]; self.endObserver = nil; }
    if (self.failureObserver) { [[NSNotificationCenter defaultCenter] removeObserver:self.failureObserver]; self.failureObserver = nil; }
    self.player = nil;
}
- (void)pause { self.attached = NO; self.generation++; [self stopPlayback]; }
- (void)restore {
    [self pause];
    UIImageView *view = self.view;
    if (view && self.hasOriginal) view.image = self.originalImage;
}
- (void)refresh {
    UIImageView *view = self.view;
    if (!view) return;
    NSDictionary *config = PggReadConfig();
    if (!PggIsEnabled(config)) { [self restore]; return; }
    NSString *path = PggString(config[@"MediaPath"]);
    BOOL bundledDefault = !path.length;
    if (bundledDefault) path = @"/Library/PreferenceBundles/PggAvatarReplace.bundle/avatar.png";
    NSString *mode = PggString(config[@"PlaybackMode"]);
    if (!mode.length) mode = @"still";
    NSString *token = [NSString stringWithFormat:@"%@|%@|%@|%@", PggIsEnabled(config) ? @"1" : @"0", path, mode, config[@"FPS"] ?: @"8"];
    if ([token isEqualToString:self.configurationToken] && self.attached && [self canRun]) return;
    self.configurationToken = token;
    [self stopPlayback]; self.generation++;
    NSUInteger generation = self.generation;
    self.attached = [self canRun];
    if (!self.attached) return;
    dispatch_async(self.decodeQueue, ^{
        NSString *resolvedPath = path;
        BOOL usable = PggFileIsUsable(resolvedPath);
        if (!usable && bundledDefault) {
            NSString *rootlessPath = @"/var/jb/Library/PreferenceBundles/PggAvatarReplace.bundle/avatar.png";
            if (PggFileIsUsable(rootlessPath)) { resolvedPath = rootlessPath; usable = YES; }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != self.generation || !self.attached || ![self canRun]) return;
            if (!usable) { [self restore]; return; }
            if ([mode isEqualToString:@"video"]) { [self startVideoAtPath:resolvedPath generation:generation]; return; }
            if ([mode isEqualToString:@"gif"]) { [self startGIFAtPath:resolvedPath config:config generation:generation]; return; }
            dispatch_async(self.decodeQueue, ^{
                UIImage *image = PggLoadThumbnail(resolvedPath);
                dispatch_async(dispatch_get_main_queue(), ^{ if (generation == self.generation && self.attached && [self canRun]) { if (image) self.view.image = image; else [self restore]; } });
            });
        });
    });
}
- (void)startGIFAtPath:(NSString *)path config:(NSDictionary *)config generation:(NSUInteger)generation {
    dispatch_async(self.decodeQueue, ^{
        NSURL *url = [NSURL fileURLWithPath:path];
        CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL);
        if (!source) {
            dispatch_async(dispatch_get_main_queue(), ^{ if (generation == self.generation) [self restore]; });
            return;
        }
        size_t count = MIN(CGImageSourceGetCount(source), PggMaxGIFFrames);
        NSMutableArray<UIImage *> *frames = [NSMutableArray arrayWithCapacity:count];
        NSMutableArray<NSNumber *> *delays = [NSMutableArray arrayWithCapacity:count];
        for (size_t i=0; i<count; i++) {
            CGImageRef frame = CGImageSourceCreateThumbnailAtIndex(source, i, (__bridge CFDictionaryRef)@{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,(id)kCGImageSourceThumbnailMaxPixelSize:@((NSInteger)PggMaxThumbnailSide),(id)kCGImageSourceShouldCacheImmediately:@YES});
            if (!frame) continue;
            [frames addObject:[UIImage imageWithCGImage:frame scale:1 orientation:UIImageOrientationUp]];
            CGImageRelease(frame);
            NSDictionary *properties = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, i, NULL));
            [delays addObject:@(PggGIFDelay(properties ?: @{}))];
        }
        CFRelease(source);
        if (!frames.count) {
            dispatch_async(dispatch_get_main_queue(), ^{ if (generation == self.generation) [self restore]; });
            return;
        }
        double fps = [config[@"FPS"] respondsToSelector:@selector(doubleValue)] ? [config[@"FPS"] doubleValue] : 8.0;
        if (!isfinite(fps)) fps = 8.0; fps = MIN(20.0, MAX(1.0, fps));
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != self.generation || !self.attached || ![self canRun]) return;
            self.gifCount = frames.count; self.gifIndex = 0;
            self.view.image = frames[0];
            dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
            self.timer = timer;
            __weak typeof(self) weakSelf = self;
            dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(MAX(1.0/fps, delays[0].doubleValue)*NSEC_PER_SEC)), DISPATCH_TIME_FOREVER, NSEC_PER_SEC/100);
            dispatch_source_set_event_handler(timer, ^{
                PggAvatarRuntime *strongSelf = weakSelf;
                if (!strongSelf || generation != strongSelf.generation || !strongSelf.attached || ![strongSelf canRun]) { [strongSelf pause]; return; }
                strongSelf.gifIndex = (strongSelf.gifIndex + 1) % frames.count;
                strongSelf.view.image = frames[strongSelf.gifIndex];
                NSTimeInterval delay = MAX(1.0/fps, delays[strongSelf.gifIndex].doubleValue);
                dispatch_source_set_timer(strongSelf.timer, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay*NSEC_PER_SEC)), DISPATCH_TIME_FOREVER, NSEC_PER_SEC/100);
            });
            dispatch_resume(timer);
        });
    });
}
- (void)startVideoAtPath:(NSString *)path generation:(NSUInteger)generation {
    dispatch_async(self.decodeQueue, ^{
        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:path] options:@{AVURLAssetPreferPreciseDurationAndTimingKey:@NO}];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (generation != self.generation || !self.attached || ![self canRun]) return;
            AVPlayerItem *item = [AVPlayerItem playerItemWithAsset:asset];
            AVPlayer *player = [AVPlayer playerWithPlayerItem:item]; player.muted = YES; player.actionAtItemEnd = AVPlayerActionAtItemEndNone;
            AVPlayerLayer *layer = [AVPlayerLayer playerLayerWithPlayer:player];
            layer.videoGravity = AVLayerVideoGravityResizeAspectFill; layer.frame = self.view.bounds;
            [self.view.layer addSublayer:layer]; self.player = player; self.playerLayer = layer;
            __weak typeof(self) weakSelf = self;
            self.endObserver = [[NSNotificationCenter defaultCenter] addObserverForName:AVPlayerItemDidPlayToEndTimeNotification object:item queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                PggAvatarRuntime *strongSelf = weakSelf;
                if (strongSelf && strongSelf.generation == generation && strongSelf.attached && [strongSelf canRun]) [player seekToTime:kCMTimeZero completionHandler:^(BOOL done) { if (done && generation == strongSelf.generation && strongSelf.attached) [player play]; }];
            }];
            self.failureObserver = [[NSNotificationCenter defaultCenter] addObserverForName:AVPlayerItemFailedToPlayToEndTimeNotification object:item queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
                PggAvatarRuntime *strongSelf = weakSelf;
                if (strongSelf && strongSelf.generation == generation) [strongSelf restore];
            }];
            [player play];
            dispatch_source_t visibilityTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
            self.timer = visibilityTimer;
            dispatch_source_set_timer(visibilityTimer, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC/2), NSEC_PER_SEC/2, NSEC_PER_SEC/10);
            dispatch_source_set_event_handler(visibilityTimer, ^{
                PggAvatarRuntime *strongSelf = weakSelf;
                if (!strongSelf || generation != strongSelf.generation || ![strongSelf canRun]) [strongSelf pause];
            });
            dispatch_resume(visibilityTimer);
        });
    });
}
@end

static BOOL PggContainsAccountText(UIView *root) {
    NSMutableArray<UIView *> *pending = [NSMutableArray arrayWithObject:root];
    NSUInteger visited = 0;
    while (pending.count && visited++ < 120) {
        UIView *view = pending.lastObject; [pending removeLastObject];
        NSString *text = [NSString stringWithFormat:@"%@ %@ %@", NSStringFromClass(view.class), view.accessibilityLabel ?: @"", view.accessibilityIdentifier ?: @""].lowercaseString;
        if ([view isKindOfClass:UILabel.class]) text = [text stringByAppendingFormat:@" %@", ((UILabel *)view).text.lowercaseString ?: @""];
        // Deliberately require an Apple Account identity marker. Generic iCloud labels
        // are not sufficient: that would accidentally target unrelated account pages.
        if ([text containsString:@"apple id"] || [text containsString:@"apple account"] || [text containsString:@"appleaccount"] || [text containsString:@"appleidheader"] || [text containsString:@"apple 账户"] || [text containsString:@"apple 帐户"] || [text containsString:@"apple 账号"]) return YES;
        if (pending.count + visited < 120) [pending addObjectsFromArray:view.subviews];
    }
    return NO;
}
static BOOL PggIsAccountHeaderController(UIViewController *controller) {
    NSString *name = NSStringFromClass(controller.class).lowercaseString;
    return [name containsString:@"aauiaccountdetails"] || [name containsString:@"appleaccount"] || [name containsString:@"accountdetails"] || [name containsString:@"appleidheader"];
}
static BOOL PggIsSettingsRootController(UIViewController *controller) {
    if (controller.navigationController.viewControllers.firstObject != controller) return NO;
    NSString *name = NSStringFromClass(controller.class).lowercaseString;
    return [name containsString:@"rootcontroller"] || [name containsString:@"rootlistcontroller"] || [name containsString:@"pslistcontroller"];
}
static UIViewController *PggOwningController(UIView *view) {
    UIResponder *responder = view;
    while ((responder = responder.nextResponder)) if ([responder isKindOfClass:UIViewController.class]) return (UIViewController *)responder;
    return nil;
}
static UIImageView *PggAvatarInCell(UITableViewCell *cell) {
    NSMutableArray<UIView *> *pending = [NSMutableArray arrayWithArray:cell.contentView.subviews];
    UIImageView *best = nil; NSUInteger visited = 0;
    while (pending.count && visited++ < 80) {
        UIView *view = pending.lastObject; [pending removeLastObject];
        if ([view isKindOfClass:UIImageView.class]) {
            CGSize size = view.bounds.size;
            if (size.width >= 28 && size.height >= 28 && size.width <= 128 && size.height <= 128 && fabs(size.width-size.height) <= 14 && !((UIImageView *)view).hidden) { best=(UIImageView *)view; break; }
        }
        if (pending.count + visited < 80) [pending addObjectsFromArray:view.subviews];
    }
    return best;
}
static void PggInspectCell(UITableViewCell *cell) {
    if (!NSBundle.mainBundle.bundleIdentifier || ![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.Preferences"]) return;
    UITableView *table = nil;
    for (UIView *p=cell.superview; p; p=p.superview) if ([p isKindOfClass:UITableView.class]) { table=(UITableView *)p; break; }
    UIViewController *controller = PggOwningController(table ?: cell);
    BOOL isRoot = PggIsSettingsRootController(controller);
    BOOL isAccountHeader = PggIsAccountHeaderController(controller);
    if (!table || !controller || controller.navigationController.topViewController != controller || (!isRoot && !isAccountHeader)) return;
    NSIndexPath *indexPath = [table indexPathForCell:cell];
    // Only the top identity row is eligible. Requiring an explicit Apple Account
    // marker also excludes rows on iCloud and other account subpages.
    if (!indexPath || indexPath.section != 0 || indexPath.row != 0 || !PggContainsAccountText(cell)) return;
    UIImageView *avatar = PggAvatarInCell(cell);
    if (!avatar) return;
    PggAvatarRuntime *runtime = objc_getAssociatedObject(avatar, &PggRuntimeStateKey);
    if (!runtime && !PggIsEnabled(PggReadConfig())) return;
    if (!runtime) { runtime = [[PggAvatarRuntime alloc] initWithView:avatar]; objc_setAssociatedObject(avatar, &PggRuntimeStateKey, runtime, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
    if (runtime.playerLayer) runtime.playerLayer.frame = avatar.bounds;
    [runtime refresh];
}

static void PggRestoreRuntimesInView(UIView *root) {
    if (!root) return;
    NSMutableArray<UIView *> *pending = [NSMutableArray arrayWithObject:root];
    NSUInteger visited = 0;
    while (pending.count && visited++ < 120) {
        UIView *view = pending.lastObject; [pending removeLastObject];
        if ([view isKindOfClass:UIImageView.class]) {
            PggAvatarRuntime *runtime = objc_getAssociatedObject(view, &PggRuntimeStateKey);
            if (runtime) [runtime restore];
        }
        if (pending.count + visited < 120) [pending addObjectsFromArray:view.subviews];
    }
}

%hook UITableViewCell
- (void)prepareForReuse { %orig; PggRestoreRuntimesInView(self); }
- (void)layoutSubviews { %orig; PggInspectCell(self); }
- (void)didMoveToWindow { %orig; if (!self.window) PggRestoreRuntimesInView(self); else PggInspectCell(self); }
%end

%ctor {
    @autoreleasepool {
        if ([NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.Preferences"]) {
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, PggInvalidateConfig, PggChangedNotification, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
            %init;
        }
    }
}
