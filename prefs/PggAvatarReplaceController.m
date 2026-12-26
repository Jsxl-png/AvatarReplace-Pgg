#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <PhotosUI/PhotosUI.h>
#import <UIKit/UIKit.h>

static NSString * const PggDiagnosticPrefsPath = @"/var/mobile/Library/Preferences/com.pgg.avatarreplace.plist";
static NSString * const PggLibraryDirectory = @"/var/mobile/Library/Application Support/PggAvatarReplace";
static NSString * const PggLibraryIndexPath = @"/var/mobile/Library/Application Support/PggAvatarReplace/library.plist";

@interface PggAvatarReplaceController : PSListController <PHPickerViewControllerDelegate>
@property(nonatomic) BOOL diagnosticSaveMode;
@end

@implementation PggAvatarReplaceController
- (NSArray *)specifiers {
    if (_specifiers) return _specifiers;
    NSMutableArray *items = [NSMutableArray array];
    [items addObject:[PSSpecifier groupSpecifierWithName:@"设置头像替换 · Pgg"]];
    PSSpecifier *status = [PSSpecifier preferenceSpecifierNamed:@"分阶段诊断：核心页面已加载" target:nil set:nil get:nil detail:nil cell:PSStaticTextCell edit:nil];
    [status setProperty:@"本版仅验证标准系统开关；不会替换头像。" forKey:@"label"];
    [items addObject:status];
    PSSpecifier *toggle = [PSSpecifier preferenceSpecifierNamed:@"诊断开关（不影响头像）" target:self set:@selector(setDiagnosticValue:specifier:) get:@selector(readDiagnosticValue:) detail:nil cell:PSSwitchCell edit:nil];
    [toggle setProperty:@"DiagnosticSwitch" forKey:@"key"];
    [toggle setProperty:PggDiagnosticPrefsPath forKey:@"defaults"];
    [toggle setProperty:@NO forKey:@"default"];
    [items addObject:toggle];
    PSSpecifier *button = [PSSpecifier preferenceSpecifierNamed:@"测试自定义按钮" target:self set:nil get:nil detail:nil cell:PSButtonCell edit:nil];
    [button setProperty:@"diagnosticButton" forKey:@"pggAction"];
    [items addObject:button];
    PSSpecifier *pickerButton = [PSSpecifier preferenceSpecifierNamed:@"测试系统照片选择器" target:self set:nil get:nil detail:nil cell:PSButtonCell edit:nil];
    [pickerButton setProperty:@"diagnosticPicker" forKey:@"pggAction"];
    [items addObject:pickerButton];
    PSSpecifier *saveButton = [PSSpecifier preferenceSpecifierNamed:@"测试导入并保存素材" target:self set:nil get:nil detail:nil cell:PSButtonCell edit:nil];
    [saveButton setProperty:@"diagnosticSave" forKey:@"pggAction"];
    [items addObject:saveButton];
    PSSpecifier *libraryButton = [PSSpecifier preferenceSpecifierNamed:@"测试读取素材库" target:self set:nil get:nil detail:nil cell:PSButtonCell edit:nil];
    [libraryButton setProperty:@"diagnosticLibrary" forKey:@"pggAction"];
    [items addObject:libraryButton];
    PSSpecifier *configureButton = [PSSpecifier preferenceSpecifierNamed:@"选择已保存素材（仅保存配置）" target:self set:nil get:nil detail:nil cell:PSButtonCell edit:nil];
    [configureButton setProperty:@"configureCandidateMedia" forKey:@"pggAction"];
    [items addObject:configureButton];
    _specifiers = items;
    return _specifiers;
}

- (NSArray<NSDictionary *> *)validLibraryItemsForCandidate {
    NSArray *raw = [NSArray arrayWithContentsOfFile:PggLibraryIndexPath];
    if (![raw isKindOfClass:NSArray.class]) return @[];
    NSMutableArray *valid = [NSMutableArray array];
    NSFileManager *manager = NSFileManager.defaultManager;
    for (id value in raw) {
        if (![value isKindOfClass:NSDictionary.class]) continue;
        NSString *identifier = value[@"id"];
        NSString *filename = value[@"file"];
        NSString *name = value[@"name"];
        NSString *mode = value[@"mode"];
        if (![identifier isKindOfClass:NSString.class] || !identifier.length ||
            ![filename isKindOfClass:NSString.class] || !filename.length ||
            [filename containsString:@".."] || [filename hasPrefix:@"/"] ||
            ![mode isKindOfClass:NSString.class] || ![@[@"still", @"gif", @"video"] containsObject:mode]) continue;
        NSString *path = [PggLibraryDirectory stringByAppendingPathComponent:filename];
        if (![manager fileExistsAtPath:path]) continue;
        [valid addObject:@{ @"id": identifier, @"name": [name isKindOfClass:NSString.class] && name.length ? name : @"已保存素材", @"mode": mode, @"path": path }];
    }
    return valid;
}

- (void)saveCandidateMediaItem:(NSDictionary *)item {
    NSString *path = item[@"path"];
    NSString *mode = item[@"mode"];
    NSString *identifier = item[@"id"];
    if (![path isKindOfClass:NSString.class] || ![mode isKindOfClass:NSString.class] || ![identifier isKindOfClass:NSString.class]) return;
    BOOL prefsExist = [[NSFileManager defaultManager] fileExistsAtPath:PggDiagnosticPrefsPath];
    NSDictionary *stored = [NSDictionary dictionaryWithContentsOfFile:PggDiagnosticPrefsPath];
    if (prefsExist && !stored) {
        [self showDiagnosticResult:@"偏好文件无法读取；为保护现有设置，未写入候选配置。" title:@"配置失败"];
        return;
    }
    NSMutableDictionary *values = [stored mutableCopy] ?: [NSMutableDictionary dictionary];
    values[@"CandidateMediaPath"] = path;
    values[@"CandidatePlaybackMode"] = mode;
    values[@"CandidateMediaID"] = identifier;
    if (![values writeToFile:PggDiagnosticPrefsPath atomically:YES]) {
        [self showDiagnosticResult:@"配置写入失败；没有启用头像替换。" title:@"配置失败"];
        return;
    }
    [self showDiagnosticResult:[NSString stringWithFormat:@"已选择“%@”。本版只保存下一阶段配置，不会替换头像。", item[@"name"]] title:@"配置已保存"];
}

- (void)configureCandidateMedia {
    NSArray<NSDictionary *> *items = [self validLibraryItemsForCandidate];
    if (!items.count) {
        [self showDiagnosticResult:@"没有可用的已保存素材；只读取索引和文件，不会修改素材库。" title:@"没有可选素材"];
        return;
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"选择下一阶段素材" message:@"本版只保存候选配置，不会启用头像替换。" preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSDictionary *item in items) {
        NSString *title = [NSString stringWithFormat:@"%@（%@）", item[@"name"], item[@"mode"]];
        [alert addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
            [self saveCandidateMediaItem:item];
        }]];
    }
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    alert.popoverPresentationController.sourceView = self.tableView;
    alert.popoverPresentationController.sourceRect = self.tableView.bounds;
    [self presentViewController:alert animated:YES completion:nil];
}

- (id)readDiagnosticValue:(PSSpecifier *)specifier {
    NSDictionary *values = [NSDictionary dictionaryWithContentsOfFile:PggDiagnosticPrefsPath];
    id value = values[[specifier propertyForKey:@"key"]];
    return [value respondsToSelector:@selector(boolValue)] ? value : @NO;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    PSSpecifier *specifier = [self specifierAtIndex:[self indexForIndexPath:indexPath]];
    NSString *action = [specifier propertyForKey:@"pggAction"];
    if ([action isEqualToString:@"diagnosticButton"]) {
        [tableView deselectRowAtIndexPath:indexPath animated:YES];
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"按钮测试成功" message:@"自定义按钮回调已执行；头像功能仍未启用。" preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    if ([action isEqualToString:@"diagnosticPicker"] || [action isEqualToString:@"diagnosticSave"]) {
        [tableView deselectRowAtIndexPath:indexPath animated:YES];
        if (self.presentedViewController) return;
        self.diagnosticSaveMode = [action isEqualToString:@"diagnosticSave"];
        PHPickerConfiguration *configuration = [[PHPickerConfiguration alloc] init];
        configuration.filter = [PHPickerFilter anyFilterMatchingSubfilters:@[PHPickerFilter.imagesFilter, PHPickerFilter.videosFilter]];
        configuration.selectionLimit = 1;
        PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:configuration];
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
        return;
    }
    if ([action isEqualToString:@"configureCandidateMedia"]) {
        [tableView deselectRowAtIndexPath:indexPath animated:YES];
        if (!self.presentedViewController) [self configureCandidateMedia];
        return;
    }
    if ([action isEqualToString:@"diagnosticLibrary"]) {
        [tableView deselectRowAtIndexPath:indexPath animated:YES];
        NSArray *items = [NSArray arrayWithContentsOfFile:PggLibraryIndexPath];
        if (!items && [[NSFileManager defaultManager] fileExistsAtPath:PggLibraryIndexPath]) {
            [self showDiagnosticResult:@"素材索引文件存在但无法读取；为保护数据，本测试没有修改任何内容。" title:@"素材库读取失败"];
            return;
        }
        if (!items) items = @[];
        NSUInteger present = 0, missing = 0, invalid = 0;
        for (id entry in items) {
            if (![entry isKindOfClass:NSDictionary.class]) { invalid++; continue; }
            id filename = entry[@"file"];
            if (![filename isKindOfClass:NSString.class] || ![filename length] || [filename containsString:@".."] || [filename hasPrefix:@"/"]) { invalid++; continue; }
            NSString *path = [PggLibraryDirectory stringByAppendingPathComponent:filename];
            if ([[NSFileManager defaultManager] fileExistsAtPath:path]) present++; else missing++;
        }
        NSString *message = [NSString stringWithFormat:@"索引 %lu 条；文件存在 %lu 条；缺失 %lu 条；无效项 %lu 条。只读检查，未作更改。", (unsigned long)items.count, (unsigned long)present, (unsigned long)missing, (unsigned long)invalid];
        [self showDiagnosticResult:message title:@"素材库只读检查"];
        return;
    }
    [super tableView:tableView didSelectRowAtIndexPath:indexPath];
}

- (void)finishDiagnosticSaveWithTemporaryURL:(NSURL *)temporaryURL error:(NSError *)loadError video:(BOOL)video extension:(NSString *)extension filename:(NSString *)filename {
    if (!temporaryURL || loadError) {
        [self showDiagnosticResult:loadError.localizedDescription ?: @"系统没有交付临时文件。" title:@"保存失败"];
        return;
    }
    NSFileManager *manager = NSFileManager.defaultManager;
    NSString *destination = [PggLibraryDirectory stringByAppendingPathComponent:filename];
    NSError *error = nil;
    BOOL copied = NO;
    if ([manager createDirectoryAtPath:PggLibraryDirectory withIntermediateDirectories:YES attributes:nil error:&error]) {
        copied = [manager copyItemAtURL:temporaryURL toURL:[NSURL fileURLWithPath:destination] error:&error];
    }
    if (!copied) {
        [self showDiagnosticResult:error.localizedDescription ?: @"无法复制素材到本机目录。" title:@"保存失败"];
        return;
    }
    NSString *mode = video ? @"video" : ([extension.lowercaseString isEqualToString:@"gif"] ? @"gif" : @"still");
    NSDictionary *item = @{ @"id": NSUUID.UUID.UUIDString, @"file": filename, @"name": video ? @"诊断视频素材" : @"诊断图片素材", @"mode": mode, @"added": @([NSDate.date timeIntervalSince1970]) };
    NSArray *oldItems = [NSArray arrayWithContentsOfFile:PggLibraryIndexPath];
    if (!oldItems && [manager fileExistsAtPath:PggLibraryIndexPath]) {
        [manager removeItemAtPath:destination error:nil];
        [self showDiagnosticResult:@"现有素材索引无法读取，为保护数据未覆盖索引；本次副本已清理。" title:@"保存失败"];
        return;
    }
    if (!oldItems) oldItems = @[];
    NSMutableArray *items = [oldItems mutableCopy];
    [items insertObject:item atIndex:0];
    if (![items writeToFile:PggLibraryIndexPath atomically:YES]) {
        [manager removeItemAtPath:destination error:nil];
        [self showDiagnosticResult:@"素材已复制但索引写入失败，已删除本次副本。" title:@"保存失败"];
        return;
    }
    [self showDiagnosticResult:@"素材已保存到本机素材目录；未启用头像替换。" title:@"导入保存成功"];
}

- (void)saveDiagnosticProvider:(NSItemProvider *)provider {
    NSString *fileType = nil;
    BOOL video = NO;
    for (NSString *type in provider.registeredTypeIdentifiers) {
        NSString *lower = type.lowercaseString;
        if ([lower containsString:@"movie"] || [lower containsString:@"video"] || [lower containsString:@"mpeg-4"] || [lower containsString:@"quicktime"]) { fileType = type; video = YES; break; }
    }
    if (!fileType) {
        for (NSString *type in provider.registeredTypeIdentifiers) {
            NSString *lower = type.lowercaseString;
            if ([lower containsString:@"image"] || [lower containsString:@"jpeg"] || [lower containsString:@"png"] || [lower containsString:@"gif"] || [lower containsString:@"heic"]) { fileType = type; break; }
        }
    }
    if (!fileType) fileType = provider.registeredTypeIdentifiers.firstObject;
    if (!fileType.length) { [self showDiagnosticResult:@"没有可读取的文件类型。" title:@"保存失败"]; return; }
    NSString *extension = provider.suggestedName.pathExtension.lowercaseString;
    NSArray *allowed = video ? @[@"mov", @"mp4", @"m4v", @"3gp"] : @[@"jpg", @"jpeg", @"png", @"gif", @"heic", @"tif", @"tiff"];
    if (![allowed containsObject:extension]) extension = video ? @"mov" : @"jpg";
    NSString *filename = [NSString stringWithFormat:@"%@.%@", NSUUID.UUID.UUIDString, extension];
    [provider loadFileRepresentationForTypeIdentifier:fileType completionHandler:^(NSURL *temporaryURL, NSError *loadError) {
        [self finishDiagnosticSaveWithTemporaryURL:temporaryURL error:loadError video:video extension:extension filename:filename];
    }];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results API_AVAILABLE(ios(14.0)) {
    PHPickerResult *result = results.firstObject;
    BOOL saveMode = self.diagnosticSaveMode;
    self.diagnosticSaveMode = NO;
    NSItemProvider *provider = result.itemProvider;
    [picker dismissViewControllerAnimated:YES completion:^{
        if (!result) {
            [self showDiagnosticResult:@"已取消选择，正常返回设置页。" title:@"选择器测试完成"];
            return;
        }
        if (saveMode) {
            [self saveDiagnosticProvider:provider];
            return;
        }
        NSArray<NSString *> *types = provider.registeredTypeIdentifiers;
        NSString *fileType = nil;
        for (NSString *type in types) {
            NSString *lower = type.lowercaseString;
            if ([lower containsString:@"movie"] || [lower containsString:@"video"] || [lower containsString:@"mpeg-4"] || [lower containsString:@"quicktime"]) { fileType = type; break; }
        }
        if (fileType) {
            [provider loadFileRepresentationForTypeIdentifier:fileType completionHandler:^(NSURL *url, NSError *error) {
                NSString *message = error || !url ? [NSString stringWithFormat:@"视频文件交付失败：%@", error.localizedDescription ?: @"无文件URL"] : @"系统已向插件交付临时视频文件；本版只读取文件大小，不会复制或保存。";
                if (url && !error) {
                    NSNumber *size = nil;
                    [url getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
                    message = [NSString stringWithFormat:@"视频文件交付成功（%llu 字节）。临时文件未复制或保存。", size.unsignedLongLongValue];
                }
                dispatch_async(dispatch_get_main_queue(), ^{ [self showDiagnosticResult:message title:@"视频读取测试"]; });
            }];
        } else {
            [provider loadObjectOfClass:UIImage.class completionHandler:^(__kindof id<NSItemProviderReading> object, NSError *error) {
                NSString *message = error || ![object isKindOfClass:UIImage.class] ? [NSString stringWithFormat:@"图片交付失败：%@", error.localizedDescription ?: @"未返回图片"] : [NSString stringWithFormat:@"图片交付成功（%.0f × %.0f）。没有保存图片。", ((UIImage *)object).size.width, ((UIImage *)object).size.height];
                dispatch_async(dispatch_get_main_queue(), ^{ [self showDiagnosticResult:message title:@"图片读取测试"]; });
            }];
        }
    }];
}

- (void)showDiagnosticResult:(NSString *)message title:(NSString *)title {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.viewIfLoaded.window || self.presentedViewController) return;
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
    });
}

- (void)setDiagnosticValue:(id)value specifier:(PSSpecifier *)specifier {
    NSMutableDictionary *values = [[NSDictionary dictionaryWithContentsOfFile:PggDiagnosticPrefsPath] mutableCopy] ?: [NSMutableDictionary dictionary];
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key.length) return;
    values[key] = @([value respondsToSelector:@selector(boolValue)] && [value boolValue]);
    [values writeToFile:PggDiagnosticPrefsPath atomically:YES];
}
@end
