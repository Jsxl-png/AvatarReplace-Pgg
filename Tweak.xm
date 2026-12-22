#import <Foundation/Foundation.h>
// Minimal diagnostic no-op runtime. Kept in Preferences-only injected dylib
// to test bundle navigation separately from image hooks/media.
__attribute__((constructor)) static void PggAvatarReplaceDiagnosticLoad(void) {
    @autoreleasepool {
        if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.Preferences"]) return;
    }
}
