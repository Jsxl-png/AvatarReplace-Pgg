#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <ImageIO/ImageIO.h>
#import <math.h>
#import <objc/runtime.h>
#import <CoreImage/CoreImage.h>

static NSString *const kPrefs = @"/var/mobile/Library/Preferences/com.pgg.avatarreplace.plist";
static UIImage *PggAvatarImage;
static NSDate *PggLastFrame;
static NSDictionary *PggConfig(void) {
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:kPrefs];
    return [d isKindOfClass:NSDictionary.class] ? d : @{};
}
static BOOL PggTreeHasAccountText(UIView *v, NSInteger depth) {
    if (depth < 0) return NO;
    if ([v isKindOfClass:UILabel.class]) {
        NSString *t=((UILabel *)v).text.lowercaseString ?: @"";
        if ([t containsString:@"apple id"] || [t containsString:@"apple account"] || [t containsString:@"icloud"]) return YES;
    }
    NSString *s=[NSString stringWithFormat:@"%@ %@ %@",NSStringFromClass(v.class),v.accessibilityLabel ?: @"",v.accessibilityIdentifier ?: @""].lowercaseString;
    if ([s containsString:@"appleaccount"] || [s containsString:@"accountheader"] || [s containsString:@"appleidheader"]) return YES;
    for (UIView *child in v.subviews) if (PggTreeHasAccountText(child,depth-1)) return YES;
    return NO;
}
static BOOL PggContainsAccountContext(UIView *v) {
    for (UIView *p=v; p; p=p.superview) if (PggTreeHasAccountText(p,3)) return YES;
    return NO;
}
static UIImage *PggLoadFrame(void) {
    NSDictionary *c=PggConfig();
    NSString *path=c[@"MediaPath"];
    if (![path isKindOfClass:NSString.class] || !path.length) path=@"/Library/PreferenceBundles/PggAvatarReplace.bundle/avatar.png";
    NSString *mode=c[@"PlaybackMode"] ?: @"still";
    UIImage *im=nil;
    if ([mode isEqual:@"video"]) {
        NSURL *url=[NSURL fileURLWithPath:path]; AVURLAsset *asset=[AVURLAsset URLAssetWithURL:url options:nil];
        AVAssetImageGenerator *g=[AVAssetImageGenerator new]; g.appliesPreferredTrackTransform=YES;
        Float64 duration=CMTimeGetSeconds(asset.duration); if (!isfinite(duration) || duration<0.1) duration=1.0;
        CMTime t=CMTimeMakeWithSeconds(fmod([NSDate.date timeIntervalSince1970],duration),30);
        CGImageRef frame=[g copyCGImageAtTime:t actualTime:NULL error:nil];
        if (frame) { im=[UIImage imageWithCGImage:frame]; CGImageRelease(frame); }
        return im;
    }
    im=[UIImage imageWithContentsOfFile:path]; if (!im) return nil;
    if ([mode isEqual:@"gif"]) {
        NSData *data=[NSData dataWithContentsOfFile:path];
        CGImageSourceRef src=data ? CGImageSourceCreateWithData((__bridge CFDataRef)data,NULL) : NULL;
        if (src) {
            size_t count=CGImageSourceGetCount(src); if (count) {
                NSTimeInterval fps=[c[@"FPS"] respondsToSelector:@selector(doubleValue)] ? [c[@"FPS"] doubleValue] : 8.0;
                if (fps<1) fps=1; if (fps>30) fps=30;
                if (!PggLastFrame || -PggLastFrame.timeIntervalSinceNow >= 1.0/fps) {
                    NSUInteger idx=(NSUInteger)([[NSDate date] timeIntervalSince1970]*fps)%count;
                    CGImageRef frame=CGImageSourceCreateImageAtIndex(src,idx,NULL);
                    if (frame) { im=[UIImage imageWithCGImage:frame scale:UIScreen.mainScreen.scale orientation:UIImageOrientationUp]; CGImageRelease(frame); PggLastFrame=[NSDate date]; }
                }
            } CGImageSourceRelease(src);
        }
    } else if ([mode isEqual:@"video"]) {
        NSURL *url=[NSURL fileURLWithPath:path]; AVURLAsset *asset=[AVURLAsset URLAssetWithURL:url options:nil];
        AVAssetImageGenerator *g=[AVAssetImageGenerator new]; g.appliesPreferredTrackTransform=YES;
        CMTime t=CMTimeMakeWithSeconds(fmod([NSDate.date timeIntervalSince1970],MAX(1,CMTimeGetSeconds(asset.duration))),30);
        CGImageRef frame= [g copyCGImageAtTime:t actualTime:NULL error:nil];
        if (frame) { im=[UIImage imageWithCGImage:frame]; CGImageRelease(frame); }
    }
    return im;
}
%hook UIImageView
- (void)didMoveToWindow {
    %orig;
    if (!self.window || ![NSBundle.mainBundle.bundleIdentifier isEqual:@"com.apple.Preferences"]) return;
    NSDictionary *c=PggConfig(); if (![c[@"Enabled"] boolValue] || !PggContainsAccountContext(self)) return;
    UIImage *im=PggLoadFrame(); if (!im) return;
    static char key; if (!objc_getAssociatedObject(self,&key)) {
        objc_setAssociatedObject(self,&key,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        self.clipsToBounds=YES; self.layer.cornerRadius=MIN(self.bounds.size.width,self.bounds.size.height)/2.0;
        __weak UIImageView *weakView=self;
        NSTimeInterval fps=[c[@"FPS"] respondsToSelector:@selector(doubleValue)] ? [c[@"FPS"] doubleValue] : 8.0;
        if (fps<1) fps=1; if (fps>20) fps=20;
        dispatch_source_t timer=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,dispatch_get_main_queue());
        dispatch_source_set_timer(timer,dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1.0/fps*NSEC_PER_SEC)),(uint64_t)(1.0/fps*NSEC_PER_SEC),NSEC_PER_SEC/50);
        dispatch_source_set_event_handler(timer,^{ UIImageView *view=weakView; if (!view || !view.window) { dispatch_source_cancel(timer); return; } NSDictionary *cfg=PggConfig(); if (![cfg[@"Enabled"] boolValue]) { dispatch_source_cancel(timer); return; } UIImage *next=PggLoadFrame(); if (next) view.image=next; });
        objc_setAssociatedObject(self,&key,timer,OBJC_ASSOCIATION_RETAIN_NONATOMIC); dispatch_resume(timer);
    }
    self.image=im;
}
%end
%ctor {
    @autoreleasepool { if ([NSBundle.mainBundle.bundleIdentifier isEqual:@"com.apple.Preferences"]) %init; }
}
