#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <PhotosUI/PhotosUI.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <UIKit/UIKit.h>

static NSString * const PggPrefsPath = @"/var/mobile/Library/Preferences/com.pgg.avatarreplace.plist";
static NSString * const PggMediaDirectory = @"/var/mobile/Library/Application Support/PggAvatarReplace";

@interface PggAvatarReplaceController : PSListController <PHPickerViewControllerDelegate, UIDocumentPickerDelegate>
@property(nonatomic) BOOL importInFlight;
@end

@implementation PggAvatarReplaceController
- (NSArray *)specifiers {
    if (_specifiers) return _specifiers;
    NSMutableArray *items = [NSMutableArray array];
    [items addObject:[PSSpecifier groupSpecifierWithName:@"设置头像替换 · Pgg"]];
    PSSpecifier *status = [PSSpecifier preferenceSpecifierNamed:@"直接从相册或文件导入；本阶段只验证导入，不会替换头像。" target:nil set:nil get:nil detail:nil cell:PSStaticTextCell edit:nil];
    [items addObject:status];
    PSSpecifier *photo = [PSSpecifier preferenceSpecifierNamed:@"从相册导入当前候选素材" target:self set:nil get:nil detail:nil cell:PSButtonCell edit:nil];
    [photo setProperty:@"pickPhotos" forKey:@"pggAction"];
    [items addObject:photo];
    PSSpecifier *file = [PSSpecifier preferenceSpecifierNamed:@"从文件导入当前候选素材" target:self set:nil get:nil detail:nil cell:PSButtonCell edit:nil];
    [file setProperty:@"pickFiles" forKey:@"pggAction"];
    [items addObject:file];
    _specifiers = items;
    return _specifiers;
}

- (NSDictionary *)settings {
    NSDictionary *values = [NSDictionary dictionaryWithContentsOfFile:PggPrefsPath];
    return [values isKindOfClass:NSDictionary.class] ? values : @{};
}

- (BOOL)writeSettings:(NSDictionary *)values {
    return [values writeToFile:PggPrefsPath atomically:YES];
}

- (void)showResult:(NSString *)message title:(NSString *)title {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.viewIfLoaded.window || self.presentedViewController) return;
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    });
}

- (void)finishImport {
    dispatch_async(dispatch_get_main_queue(), ^{ self.importInFlight = NO; });
}

- (void)openPhotoPicker {
    if (self.importInFlight || self.presentedViewController || self.isBeingPresented || self.isBeingDismissed || !self.viewIfLoaded.window) return;
    self.importInFlight = YES;
    PHPickerConfiguration *configuration = [[PHPickerConfiguration alloc] init];
    configuration.filter = [PHPickerFilter anyFilterMatchingSubfilters:@[PHPickerFilter.imagesFilter, PHPickerFilter.videosFilter]];
    configuration.selectionLimit = 1;
    configuration.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCurrent;
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:configuration];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)openFilePicker {
    if (self.importInFlight || self.presentedViewController || self.isBeingPresented || self.isBeingDismissed || !self.viewIfLoaded.window) return;
    self.importInFlight = YES;
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeImage, UTTypeMovie] asCopy:NO];
    picker.delegate = self;
    picker.allowsMultipleSelection = NO;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    PSSpecifier *specifier = [self specifierAtIndex:[self indexForIndexPath:indexPath]];
    NSString *action = [specifier propertyForKey:@"pggAction"];
    if ([action isEqualToString:@"pickPhotos"] || [action isEqualToString:@"pickFiles"]) {
        [tableView deselectRowAtIndexPath:indexPath animated:YES];
        if ([action isEqualToString:@"pickPhotos"]) [self openPhotoPicker];
        else [self openFilePicker];
        return;
    }
    [super tableView:tableView didSelectRowAtIndexPath:indexPath];
}

- (NSString *)safeExtensionForURL:(NSURL *)url video:(BOOL *)videoOut {
    NSString *ext = url.pathExtension.lowercaseString;
    NSArray *videoExts = @[@"mov", @"mp4", @"m4v", @"3gp"];
    NSArray *imageExts = @[@"jpg", @"jpeg", @"png", @"gif", @"heic", @"tif", @"tiff", @"webp"];
    BOOL video = [videoExts containsObject:ext];
    if (!video && ![imageExts containsObject:ext]) return nil;
    if (videoOut) *videoOut = video;
    return ext;
}

- (void)importURL:(NSURL *)sourceURL {
    if (!sourceURL.isFileURL) { [self showResult:@"选择结果不是本地文件。" title:@"导入失败"]; return; }
    BOOL isVideo = NO;
    NSString *ext = [self safeExtensionForURL:sourceURL video:&isVideo];
    if (!ext) { [self showResult:@"仅支持常见图片、GIF 和视频格式。" title:@"格式不支持"]; return; }
    NSFileManager *fm = NSFileManager.defaultManager;
    NSError *error = nil;
    if ([fm destinationOfSymbolicLinkAtPath:sourceURL.path error:nil]) {
        [self showResult:@"不接受符号链接文件。" title:@"导入失败"]; return;
    }
    NSDictionary *attrs = [fm attributesOfItemAtPath:sourceURL.path error:&error];
    unsigned long long size = [attrs[NSFileSize] unsignedLongLongValue];
    if (error || ![attrs[NSFileType] isEqual:NSFileTypeRegular] || size == 0 || size > 64ULL * 1024ULL * 1024ULL) {
        [self showResult:@"文件无法读取，或超过 64 MB 限制。" title:@"导入失败"]; return;
    }
    BOOL mediaDirectoryExists = [fm fileExistsAtPath:PggMediaDirectory];
    if (mediaDirectoryExists) {
        NSDictionary *directoryAttrs = [fm attributesOfItemAtPath:PggMediaDirectory error:&error];
        if (error || ![directoryAttrs[NSFileType] isEqual:NSFileTypeDirectory]) {
            [self showResult:@"素材目录类型异常；为避免写入其他位置，已停止导入。" title:@"导入失败"]; return;
        }
    } else if (![fm createDirectoryAtPath:PggMediaDirectory withIntermediateDirectories:YES attributes:nil error:&error]) {
        [self showResult:error.localizedDescription ?: @"无法创建应用素材目录。" title:@"导入失败"]; return;
    }
    if ([fm destinationOfSymbolicLinkAtPath:PggMediaDirectory error:nil]) {
        [self showResult:@"应用素材目录是符号链接；为避免越界写入，已停止导入。" title:@"导入失败"]; return;
    }
    NSString *destination = [PggMediaDirectory stringByAppendingPathComponent:[NSString stringWithFormat:@"active-%@.%@", NSUUID.UUID.UUIDString, ext]];
    NSString *staging = [PggMediaDirectory stringByAppendingPathComponent:[NSString stringWithFormat:@"incoming-%@.%@", NSUUID.UUID.UUIDString, ext]];
    if (![fm copyItemAtURL:sourceURL toURL:[NSURL fileURLWithPath:staging] error:&error]) {
        [fm removeItemAtPath:staging error:nil];
        [self showResult:error.localizedDescription ?: @"无法复制所选文件。" title:@"导入失败"]; return;
    }
    NSDictionary *old = [NSDictionary dictionaryWithContentsOfFile:PggPrefsPath];
    BOOL prefsExist = [fm fileExistsAtPath:PggPrefsPath];
    if (prefsExist && ![old isKindOfClass:NSDictionary.class]) {
        [fm removeItemAtPath:staging error:nil];
        [self showResult:@"偏好文件无法读取，为保护已有设置未保存候选。" title:@"导入失败"]; return;
    }
    if (![old isKindOfClass:NSDictionary.class]) old = @{};
    NSString *oldPath = [old[@"CandidateMediaPath"] isKindOfClass:NSString.class] ? old[@"CandidateMediaPath"] : nil;
    NSMutableDictionary *updated = [old mutableCopy];
    updated[@"CandidateMediaPath"] = destination;
    updated[@"CandidatePlaybackMode"] = isVideo ? @"video" : ([ext isEqualToString:@"gif"] ? @"gif" : @"still");
    updated[@"CandidateMediaID"] = NSUUID.UUID.UUIDString;
    updated[@"Enabled"] = @NO;
    if (![fm moveItemAtPath:staging toPath:destination error:&error]) {
        [fm removeItemAtPath:staging error:nil];
        [self showResult:error.localizedDescription ?: @"无法保存所选文件。" title:@"导入失败"]; return;
    }
    if (![self writeSettings:updated]) {
        [fm removeItemAtPath:destination error:nil];
        [self showResult:@"配置写入失败；当前头像不会改变。" title:@"导入失败"]; return;
    }
    NSString *normalizedOldPath = oldPath.stringByStandardizingPath;
    NSString *oldBase = normalizedOldPath.lastPathComponent.stringByDeletingPathExtension;
    NSString *oldUUID = oldBase.length > 7 && [oldBase hasPrefix:@"active-"] ? [oldBase substringFromIndex:7] : @"";
    BOOL generatedCandidate = [[NSUUID alloc] initWithUUIDString:oldUUID] != nil;
    NSDictionary *oldAttrs = oldPath.length ? [fm attributesOfItemAtPath:normalizedOldPath error:nil] : nil;
    BOOL safeOldFile = generatedCandidate && [self safeExtensionForURL:[NSURL fileURLWithPath:normalizedOldPath] video:nil] != nil && [oldAttrs[NSFileType] isEqual:NSFileTypeRegular];
    if (safeOldFile && [normalizedOldPath.stringByDeletingLastPathComponent isEqualToString:PggMediaDirectory] && ![normalizedOldPath isEqualToString:destination]) [fm removeItemAtPath:normalizedOldPath error:nil];
    [self showResult:@"媒体已导入并保存为当前候选。这个验证版没有启用头像替换。" title:@"导入成功"];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results API_AVAILABLE(ios(14.0)) {
    PHPickerResult *result = results.firstObject;
    [picker dismissViewControllerAnimated:YES completion:^{
        if (!result) { [self finishImport]; return; }
        NSItemProvider *provider = result.itemProvider;
        if (!provider) { [self showResult:@"未收到相册项目。" title:@"导入失败"]; [self finishImport]; return; }
        NSString *type = nil;
        BOOL video = NO;
        for (NSString *candidate in provider.registeredTypeIdentifiers) {
            UTType *candidateType = [UTType typeWithIdentifier:candidate];
            if ([candidateType conformsToType:UTTypeMovie]) { type = candidate; video = YES; break; }
        }
        if (!type) {
            for (NSString *candidate in provider.registeredTypeIdentifiers) {
                UTType *candidateType = [UTType typeWithIdentifier:candidate];
                if ([candidateType conformsToType:UTTypeImage]) { type = candidate; break; }
            }
        }
        if (!type.length) { [self showResult:@"相册没有提供支持的图片或视频格式。" title:@"导入失败"]; [self finishImport]; return; }
        [provider loadFileRepresentationForTypeIdentifier:type completionHandler:^(NSURL *temporaryURL, NSError *loadError) {
            if (loadError || !temporaryURL) {
                [self showResult:loadError.localizedDescription ?: @"相册没有交付媒体文件。" title:@"导入失败"];
                [self finishImport]; return;
            }
            NSFileManager *fm = NSFileManager.defaultManager;
            if ([fm destinationOfSymbolicLinkAtPath:temporaryURL.path error:nil]) {
                [self showResult:@"相册返回了不安全的文件链接。" title:@"导入失败"];
                [self finishImport]; return;
            }
            NSDictionary *attrs = [fm attributesOfItemAtPath:temporaryURL.path error:nil];
            unsigned long long size = [attrs[NSFileSize] unsignedLongLongValue];
            if (![attrs[NSFileType] isEqual:NSFileTypeRegular] || size == 0 || size > 64ULL * 1024ULL * 1024ULL) {
                [self showResult:@"相册媒体无法读取或超过 64 MB 限制。" title:@"导入失败"];
                [self finishImport]; return;
            }
            NSArray *videoExts = @[@"mov", @"mp4", @"m4v", @"3gp"];
            NSArray *imageExts = @[@"jpg", @"jpeg", @"png", @"gif", @"heic", @"tif", @"tiff", @"webp"];
            NSString *ext = temporaryURL.pathExtension.lowercaseString;
            UTType *selectedType = [UTType typeWithIdentifier:type];
            if (video && ![videoExts containsObject:ext]) ext = selectedType.preferredFilenameExtension.lowercaseString;
            if (!video && ![imageExts containsObject:ext]) ext = selectedType.preferredFilenameExtension.lowercaseString;
            BOOL validExtension = video ? [videoExts containsObject:ext] : [imageExts containsObject:ext];
            if (!validExtension) {
                [self showResult:@"相册交付了未支持的文件格式，未尝试重命名或保存。" title:@"导入失败"];
                [self finishImport]; return;
            }
            NSString *staged = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"pgg-import-%@.%@", NSUUID.UUID.UUIDString, ext]];
            NSError *copyError = nil;
            if (![fm copyItemAtURL:temporaryURL toURL:[NSURL fileURLWithPath:staged] error:&copyError]) {
                [fm removeItemAtPath:staged error:nil];
                [self showResult:copyError.localizedDescription ?: @"无法暂存相册媒体。" title:@"导入失败"];
                [self finishImport]; return;
            }
            [self importURL:[NSURL fileURLWithPath:staged]];
            [fm removeItemAtPath:staged error:nil];
            [self finishImport];
        }];
    }];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    if (!url) { [self finishImport]; return; }
    BOOL access = [url startAccessingSecurityScopedResource];
    [self importURL:url];
    if (access) [url stopAccessingSecurityScopedResource];
    [self finishImport];
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    [self finishImport];
}

@end
