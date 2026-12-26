#!/usr/bin/env python3
"""Static safety checks for the staged, configuration-only candidate.

This phase deliberately keeps Tweak.xm as a Preferences-only no-op. These are
source checks, not a substitute for an iOS device test.
"""
from pathlib import Path

root = Path(__file__).parent
runtime = (root / "Tweak.xm").read_text()
prefs = (root / "prefs/PggAvatarReplaceController.m").read_text()
checks = {
    "Preferences-only injection": 'isEqualToString:@"com.apple.Preferences"' in runtime,
    "runtime remains no-op": "Minimal diagnostic no-op runtime" in runtime and "%hook" not in runtime,
    "candidate action is wired": 'configureCandidateMedia' in prefs and 'pggAction' in prefs,
    "candidate writes only candidate keys": 'CandidateMediaPath' in prefs and 'CandidatePlaybackMode' in prefs and 'CandidateMediaID' in prefs,
    "candidate does not enable runtime": 'values[@"Enabled"]' not in prefs and 'values[@"MediaPath"]' not in prefs,
    "candidate protects unreadable prefs": "prefsExist && !stored" in prefs and "未写入候选配置" in prefs,
    "candidate does not mutate library": 'saveCandidateMediaItem' in prefs and 'writeLibraryItems' not in prefs[prefs.index('- (void)saveCandidateMediaItem'):prefs.index('- (void)configureCandidateMedia')],
    "candidate validates relative filenames": '[filename containsString:@".."]' in prefs and '[filename hasPrefix:@"/"]' in prefs,
    "candidate requires existing file": 'fileExistsAtPath:path' in prefs,
    "candidate handles empty library": '没有可用的已保存素材' in prefs,
    "candidate has explicit no-enable message": '不会启用头像替换' in prefs,
    "diagnostic library remains read-only": '测试读取素材库' in prefs and '只读检查，未作更改。' in prefs,
}
failed = [name for name, passed in checks.items() if not passed]
for name, passed in checks.items():
    print(("PASS" if passed else "FAIL") + "  " + name)
if failed:
    raise SystemExit(f"{len(failed)} static check(s) failed")
print(f"All {len(checks)} staged-candidate checks passed; no device execution implied.")
