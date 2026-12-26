#!/usr/bin/env python3
"""Static checks for the direct-import, runtime-disabled candidate."""
from pathlib import Path

root = Path(__file__).parent
runtime = (root / "Tweak.xm").read_text()
prefs = (root / "prefs/PggAvatarReplaceController.m").read_text()
checks = {
    "Preferences-only no-op runtime": 'isEqualToString:@"com.apple.Preferences"' in runtime and "Minimal diagnostic no-op runtime" in runtime and "%hook" not in runtime,
    "Photos direct picker wired": 'PHPickerViewController' in prefs and 'pickPhotos' in prefs,
    "Files direct picker wired": 'UIDocumentPickerViewController' in prefs and 'pickFiles' in prefs,
    "Files picker uses security-scoped original": 'asCopy:NO' in prefs and 'startAccessingSecurityScopedResource' in prefs and 'stopAccessingSecurityScopedResource' in prefs,
    "cancel is checked before provider access": prefs.index('if (!result) { [self finishImport]; return; }') < prefs.index('NSItemProvider *provider = result.itemProvider;'),
    "picker/import re-entry is guarded": 'importInFlight' in prefs and 'documentPickerWasCancelled' in prefs and 'finishImport' in prefs,
    "Photos size is checked before temporary copy": prefs.index('size > 64ULL * 1024ULL * 1024ULL') < prefs.index('copyItemAtURL:temporaryURL'),
    "import source and directory symlinks are rejected": 'destinationOfSymbolicLinkAtPath:sourceURL.path' in prefs and 'destinationOfSymbolicLinkAtPath:PggMediaDirectory' in prefs,
    "supported image/video formats are allowlisted": '@"mov"' in prefs and '@"gif"' in prefs and '@"heic"' in prefs,
    "Photos type uses UTI conformance": 'conformsToType:UTTypeMovie' in prefs and 'conformsToType:UTTypeImage' in prefs,
    "single current candidate only": 'CandidateMediaPath' in prefs and 'CandidatePlaybackMode' in prefs and 'CandidateMediaID' in prefs,
    "candidate is explicitly disabled": 'updated[@"Enabled"] = @NO' in prefs and 'updated[@"MediaPath"]' not in prefs,
    "no saved-library selector/index": 'library.plist' not in prefs and 'configureCandidateMedia' not in prefs and '选择已保存素材' not in prefs,
    "old-candidate cleanup requires regular generated file": 'generatedCandidate' in prefs and 'oldAttrs[NSFileType] isEqual:NSFileTypeRegular' in prefs,
    "copies before replacing candidate path": 'copyItemAtURL:sourceURL' in prefs and 'moveItemAtPath:staging toPath:destination' in prefs,
    "honest no-replacement UI message": '本阶段只验证导入，不会替换头像' in prefs and '这个验证版没有启用头像替换' in prefs,
}
failed = [name for name, passed in checks.items() if not passed]
for name, passed in checks.items():
    print(("PASS" if passed else "FAIL") + "  " + name)
if failed:
    raise SystemExit(f"{len(failed)} static check(s) failed")
print(f"All {len(checks)} direct-import staged checks passed; no device execution implied.")
