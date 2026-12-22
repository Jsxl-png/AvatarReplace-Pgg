#import <Foundation/Foundation.h>

// Crash-containment hotfix for an Objective-C class-map failure observed
// while Preferences loads the previous tweak binary on iOS 16.3 / RootHide.
// Intentionally leave runtime hooks disabled until this load-time fault is
// isolated and verified on-device. The preference bundle remains available.
__attribute__((constructor)) static void PggAvatarReplaceSafeLoad(void) {
    @autoreleasepool {
        if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.Preferences"]) return;
    }
}
