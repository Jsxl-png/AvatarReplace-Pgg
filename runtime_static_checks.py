#!/usr/bin/env python3
"""Static safety/regression checks for AvatarReplace/Tweak.xm; not an iOS runtime test."""
from pathlib import Path

src = Path(__file__).with_name("Tweak.xm").read_text()
checks = {
    "Preferences-only injection": 'isEqualToString:@"com.apple.Preferences"' in src,
    "disabled-by-default gate before runtime allocation": "if (!runtime && !PggIsEnabled(PggReadConfig())) return;" in src,
    "narrow Settings root/account-header controller gates": "PggIsSettingsRootController(controller)" in src and "PggIsAccountHeaderController(controller)" in src,
    "top identity row only": "indexPath.section != 0 || indexPath.row != 0" in src,
    "no generic iCloud eligibility marker": 'containsString:@"icloud"' not in src,
    "bounded input size": "PggMaxInputBytes = 64 * 1024 * 1024" in src,
    "bounded GIF frame count": "PggMaxGIFFrames = 100" in src,
    "thumbnail decode cap": "PggMaxThumbnailSide = 256.0" in src,
    "serialized asynchronous decode": "dispatch_queue_create(\"com.pgg.avatarreplace.decode\", DISPATCH_QUEUE_SERIAL)" in src,
    "config cached and Darwin invalidated": "PggCachedConfig" in src and "PggInvalidateConfig" in src and "PggChangedNotification" in src,
    "background path validation": "dispatch_async(self.decodeQueue" in src and "PggFileIsUsable(resolvedPath)" in src,
    "GIF source delay used": "PggGIFDelay(properties ?: @{})" in src,
    "video muted and failed playback restored": "player.muted = YES" in src and "AVPlayerItemFailedToPlayToEndTimeNotification" in src and "[strongSelf restore]" in src,
    "original restored on disable/invalid/reuse": "if (!PggIsEnabled(config)) { [self restore]; return; }" in src and "if (!usable) { [self restore]; return; }" in src and "prepareForReuse" in src,
    "foreground/visibility-aware": "UIApplicationDidEnterBackgroundNotification" in src and "UIApplicationDidBecomeActiveNotification" in src and "[strongSelf canRun]" in src,
}
failed = [name for name, passed in checks.items() if not passed]
for name, passed in checks.items():
    print(("PASS" if passed else "FAIL") + "  " + name)
if failed:
    raise SystemExit(f"{len(failed)} static check(s) failed")
print(f"All {len(checks)} static checks passed; no device execution implied.")
