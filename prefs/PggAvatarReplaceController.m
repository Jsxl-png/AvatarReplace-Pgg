#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <UIKit/UIKit.h>
#import <PhotosUI/PhotosUI.h>
#import <AVFoundation/AVFoundation.h>
#import <ImageIO/ImageIO.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <objc/runtime.h>

static const void *PggCellItemIDKey = &PggCellItemIDKey;

static NSString * const PggPrefsPath = @"/var/mobile/Library/Preferences/com.pgg.avatarreplace.plist";
static NSString * const PggLibraryDirectory = @"/var/mobile/Library/Application Support/PggAvatarReplace";
static NSString * const PggLibraryIndexName = @"library.plist";
static NSString * const PggChangedNotification = @"com.pgg.avatarreplace/preferences.changed";
static NSUInteger const PggImageLimit = 50 * 1024 * 1024;
static NSUInteger const PggVideoLimit = 64 * 1024 * 1024;

static NSOperationQueue *PggThumbnailQueue(void) {
    static NSOperationQueue *queue;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        queue = [NSOperationQueue new];
        queue.name = @"com.pgg.avatarreplace.thumbnails";
        queue.maxConcurrentOperationCount = 2;
        queue.qualityOfService = NSQualityOfServiceUtility;
    });
    return queue;
}

static UIImage *PggThumbnailAtPath(NSString *path, NSString *mode) {
    if ([mode isEqual:@"video"]) {
        AVAssetImageGenerator *generator = [AVAssetImageGenerator assetImageGeneratorWithAsset:[AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:path] options:nil]];
        generator.appliesPreferredTrackTransform = YES;
        generator.maximumSize = CGSizeMake(240, 240);
        CGImageRef frame = [generator copyCGImageAtTime:kCMTimeZero actualTime:NULL error:nil];
        if (!frame) return nil;
        UIImage *image = [UIImage imageWithCGImage:frame]; CGImageRelease(frame); return image;
    }
    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], NULL);
    if (!source || CGImageSourceGetCount(source) == 0) { if (source) CFRelease(source); return nil; }
    NSDictionary *options = @{(id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
                              (id)kCGImageSourceThumbnailMaxPixelSize: @240,
                              (id)kCGImageSourceCreateThumbnailWithTransform: @YES,
                              (id)kCGImageSourceShouldCacheImmediately: @YES};
    CGImageRef thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    CFRelease(source);
    if (!thumb) return nil;
    UIImage *image = [UIImage imageWithCGImage:thumb]; CGImageRelease(thumb); return image;
}

@interface PggMediaLibraryController : UITableViewController
@property (nonatomic, copy) NSArray<NSDictionary *> *items;
@property (nonatomic, copy) NSString *activePath;
@property (nonatomic, copy) void (^onSelect)(NSDictionary *item);
@property (nonatomic, copy) void (^onDelete)(NSDictionary *item);
@end

@implementation PggMediaLibraryController
- (void)viewDidLoad { [super viewDidLoad]; self.title = @"素材库"; self.tableView.rowHeight = 72; self.tableView.tableFooterView = [UIView new]; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return self.items.count; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"media"];
    if (!cell) { cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"media"]; cell.imageView.layer.cornerRadius = 8; cell.imageView.clipsToBounds = YES; cell.imageView.contentMode = UIViewContentModeScaleAspectFill; cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator; }
    NSDictionary *item = self.items[indexPath.row]; NSString *itemID = [item[@"id"] isKindOfClass:NSString.class] ? item[@"id"] : @"";
    objc_setAssociatedObject(cell, PggCellItemIDKey, itemID, OBJC_ASSOCIATION_COPY_NONATOMIC);
    cell.textLabel.text = [item[@"name"] isKindOfClass:NSString.class] ? item[@"name"] : @"素材";
    NSString *mode = [item[@"mode"] isKindOfClass:NSString.class] ? item[@"mode"] : @"still";
    NSString *resolvedPath = [item[@"resolvedPath"] isKindOfClass:NSString.class] ? item[@"resolvedPath"] : @"";
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@%@", mode, [self.activePath isEqual:resolvedPath] ? @"　·　使用中" : @""];
    cell.imageView.image = [UIImage systemImageNamed:@"photo"];
    if (resolvedPath.length && PggThumbnailQueue().operationCount < 32) [PggThumbnailQueue() addOperationWithBlock:^{
        UIImage *thumb = PggThumbnailAtPath(resolvedPath, mode);
        [[NSOperationQueue mainQueue] addOperationWithBlock:^{
            NSString *currentID = objc_getAssociatedObject(cell, PggCellItemIDKey);
            if ([currentID isEqualToString:itemID] && [tableView.visibleCells containsObject:cell]) {
                cell.imageView.image = thumb ?: [UIImage systemImageNamed:@"photo"];
                [cell setNeedsLayout];
            }
        }];
    }];
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath { [tableView deselectRowAtIndexPath:indexPath animated:YES]; if (self.onSelect) self.onSelect(self.items[indexPath.row]); }
- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath { return YES; }
- (UITableViewCellEditingStyle)tableView:(UITableView *)tableView editingStyleForRowAtIndexPath:(NSIndexPath *)indexPath { return UITableViewCellEditingStyleDelete; }
- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)indexPath { if (style != UITableViewCellEditingStyleDelete) return; NSDictionary *item = self.items[indexPath.row]; UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"删除这项素材？" message:@"将删除本机副本。删除当前使用的素材会关闭头像替换。" preferredStyle:UIAlertControllerStyleAlert]; [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]]; [alert addAction:[UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *a) { if (self.onDelete) self.onDelete(item); }]]; [self presentViewController:alert animated:YES completion:nil]; }
@end

@interface PggAvatarReplaceController : PSListController <PHPickerViewControllerDelegate>
@property (nonatomic, strong) UIImageView *heroAvatarView;
@property (nonatomic, strong) UILabel *heroTitleLabel;
@property (nonatomic, strong) UILabel *heroSubtitleLabel;
@property (nonatomic, copy) NSString *heroMediaPath;
@property (nonatomic, copy) NSString *pendingImportName;
@property (nonatomic) BOOL libraryIndexUnreadable;
@property (nonatomic) BOOL settingsUnreadable;
@end

@implementation PggAvatarReplaceController

- (NSMutableDictionary *)settings {
    NSData *data = [NSData dataWithContentsOfFile:PggPrefsPath];
    if (!data) { self.settingsUnreadable = [[NSFileManager defaultManager] fileExistsAtPath:PggPrefsPath]; return [NSMutableDictionary dictionary]; }
    id value = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListMutableContainers format:NULL error:NULL];
    if (![value isKindOfClass:NSMutableDictionary.class]) { self.settingsUnreadable = YES; return [NSMutableDictionary dictionary]; }
    self.settingsUnreadable = NO;
    return value;
}

- (NSString *)libraryIndexPath {
    return [PggLibraryDirectory stringByAppendingPathComponent:PggLibraryIndexName];
}

- (NSArray<NSDictionary *> *)libraryItems {
    NSString *indexPath = [self libraryIndexPath];
    NSData *data = [NSData dataWithContentsOfFile:indexPath];
    if (!data) { self.libraryIndexUnreadable = [[NSFileManager defaultManager] fileExistsAtPath:indexPath]; return @[]; }
    id raw = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL];
    if (![raw isKindOfClass:NSArray.class]) { self.libraryIndexUnreadable = YES; return @[]; }
    self.libraryIndexUnreadable = NO;
    NSMutableArray *valid = [NSMutableArray array];
    for (id value in (NSArray *)raw) {
        if (![value isKindOfClass:NSDictionary.class]) { self.libraryIndexUnreadable = YES; continue; }
        id identifier = value[@"id"], file = value[@"file"], name = value[@"name"], mode = value[@"mode"];
        if (![identifier isKindOfClass:NSString.class] || ![file isKindOfClass:NSString.class] || ![name isKindOfClass:NSString.class] || ![mode isKindOfClass:NSString.class] || ![@[@"still", @"gif", @"video"] containsObject:mode] || [file containsString:@".."] || [file hasPrefix:@"/"]) { self.libraryIndexUnreadable = YES; continue; }
        [valid addObject:@{@"id": identifier, @"file": file, @"name": name, @"mode": mode,
                           @"added": [value[@"added"] isKindOfClass:NSNumber.class] ? value[@"added"] : @0}];
    }
    return valid;
}

- (BOOL)writeLibraryItems:(NSArray<NSDictionary *> *)items error:(NSError **)error {
    if (self.libraryIndexUnreadable) {
        if (error) *error = [NSError errorWithDomain:@"PggAvatarReplace" code:12 userInfo:@{NSLocalizedDescriptionKey: @"素材库索引损坏或包含无效条目；为保护现有数据，未覆盖索引。请先备份/修复 library.plist。"}];
        return NO;
    }
    NSFileManager *manager = NSFileManager.defaultManager;
    if (![manager createDirectoryAtPath:PggLibraryDirectory withIntermediateDirectories:YES attributes:nil error:error]) return NO;
    if (![items writeToFile:[self libraryIndexPath] atomically:YES]) {
        if (error) *error = [NSError errorWithDomain:@"PggAvatarReplace" code:10 userInfo:@{NSLocalizedDescriptionKey: @"素材库索引写入失败。请检查存储空间与目录权限。"}];
        return NO;
    }
    return YES;
}

- (NSString *)absolutePathForItem:(NSDictionary *)item {
    NSString *relative = item[@"file"];
    if (![relative isKindOfClass:NSString.class] || relative.length == 0 || [relative containsString:@".."] || [relative hasPrefix:@"/"]) return nil;
    return [PggLibraryDirectory stringByAppendingPathComponent:relative];
}

- (BOOL)saveValues:(NSDictionary *)values {
    NSMutableDictionary *settings = [self settings];
    if (self.settingsUnreadable) { [self showMessage:@"偏好文件损坏；为保护现有设置，未覆盖文件。请先备份并修复 com.pgg.avatarreplace.plist。" title:@"设置不可写"];
        return NO;
    }
    [settings addEntriesFromDictionary:values];
    if (![settings writeToFile:PggPrefsPath atomically:YES]) {
        [self showMessage:@"设置写入失败。请检查存储空间与偏好目录权限；原设置未确认更改。" title:@"保存失败"];
        return NO;
    }
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), (__bridge CFStringRef)PggChangedNotification, NULL, NULL, YES);
    [self updateHero];
    return YES;
}

- (void)savePreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (key.length) [self saveValues:@{key: value ?: @NO}];
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {
    id value = [self settings][[specifier propertyForKey:@"key"]];
    id fallback = [specifier propertyForKey:@"default"] ?: @NO;
    if ([fallback isKindOfClass:NSNumber.class] && ![value isKindOfClass:NSNumber.class]) return fallback;
    if ([fallback isKindOfClass:NSString.class] && ![value isKindOfClass:NSString.class]) return fallback;
    return value ?: fallback;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"头像替换";
    self.tableView.backgroundColor = [UIColor colorWithRed:0.95 green:0.95 blue:0.97 alpha:1];
    [self installHeroHeader];
    [self updateHero];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadSpecifiers];
    [self updateHero];
}

- (void)installHeroHeader {
    CGFloat width = CGRectGetWidth(self.view.bounds);
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, 184)];
    header.backgroundColor = [UIColor colorWithRed:0.95 green:0.95 blue:0.97 alpha:1];
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(16, 14, MAX(0, width - 32), 156)];
    card.backgroundColor = UIColor.whiteColor;
    card.layer.cornerRadius = 20;
    card.layer.masksToBounds = YES;
    [header addSubview:card];
    UIImageView *avatar = [[UIImageView alloc] initWithFrame:CGRectMake(18, 30, 92, 92)];
    avatar.contentMode = UIViewContentModeScaleAspectFill;
    avatar.layer.cornerRadius = 46;
    avatar.layer.borderWidth = 3;
    avatar.layer.borderColor = [UIColor colorWithRed:0.88 green:0.84 blue:1 alpha:1].CGColor;
    avatar.clipsToBounds = YES;
    [card addSubview:avatar];
    self.heroAvatarView = avatar;
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(126, 48, MAX(0, CGRectGetWidth(card.bounds) - 142), 30)];
    title.font = [UIFont systemFontOfSize:22 weight:UIFontWeightBold];
    title.textColor = [UIColor colorWithRed:0.16 green:0.16 blue:0.22 alpha:1];
    [card addSubview:title];
    self.heroTitleLabel = title;
    UILabel *subtitle = [[UILabel alloc] initWithFrame:CGRectMake(127, 82, MAX(0, CGRectGetWidth(card.bounds) - 142), 40)];
    subtitle.font = [UIFont systemFontOfSize:13];
    subtitle.textColor = UIColor.secondaryLabelColor;
    subtitle.numberOfLines = 2;
    [card addSubview:subtitle];
    self.heroSubtitleLabel = subtitle;
    self.tableView.tableHeaderView = header;
}

- (UIImage *)builtinAvatar {
    NSBundle *bundle = [NSBundle bundleForClass:self.class];
    NSString *path = [bundle pathForResource:@"avatar" ofType:@"png"];
    return path ? [UIImage imageWithContentsOfFile:path] : nil;
}

- (void)updateHero {
    if (!self.isViewLoaded) return;
    NSDictionary *settings = [self settings];
    BOOL enabled = [settings[@"Enabled"] respondsToSelector:@selector(boolValue)] && [settings[@"Enabled"] boolValue];
    NSString *path = [settings[@"MediaPath"] isKindOfClass:NSString.class] ? settings[@"MediaPath"] : nil;
    NSString *mode = [settings[@"PlaybackMode"] isKindOfClass:NSString.class] ? settings[@"PlaybackMode"] : @"still";
    self.heroMediaPath = path;
    self.heroAvatarView.image = [self builtinAvatar];
    if (path.length) [PggThumbnailQueue() addOperationWithBlock:^{
        UIImage *thumbnail = PggThumbnailAtPath(path, mode);
        [[NSOperationQueue mainQueue] addOperationWithBlock:^{
            if ([self.heroMediaPath isEqualToString:path] && thumbnail) self.heroAvatarView.image = thumbnail;
        }];
    }];
    self.heroTitleLabel.text = @"Pgg";
    self.heroSubtitleLabel.text = enabled ? @"动态头像已启用 · 本机素材" : @"关闭时显示系统原有头像";
}

- (PSSpecifier *)group:(NSString *)title footer:(NSString *)footer {
    PSSpecifier *group = [PSSpecifier groupSpecifierWithName:title];
    if (footer.length) [group setProperty:footer forKey:@"footerText"];
    return group;
}

- (PSSpecifier *)button:(NSString *)title action:(NSString *)action value:(NSString *)value {
    PSSpecifier *specifier = [PSSpecifier preferenceSpecifierNamed:title target:self set:nil get:nil detail:nil cell:PSButtonCell edit:nil];
    [specifier setProperty:action forKey:@"pggAction"];
    if (value) [specifier setProperty:value forKey:@"pggValue"];
    return specifier;
}

- (NSArray *)specifiers {
    if (_specifiers) return _specifiers;
    NSMutableArray *specifiers = [NSMutableArray array];
    [specifiers addObject:[self group:@"设置头像替换 · Pgg" footer:@"1.1.3 分阶段恢复候选：设置页、素材库和导入界面已恢复；头像运行时仍关闭，当前不会实际替换设置头像。已显式链接页面使用的系统框架。"]];
    PSSpecifier *enabled = [PSSpecifier preferenceSpecifierNamed:@"启用动态头像" target:self set:@selector(savePreferenceValue:specifier:) get:@selector(readPreferenceValue:) detail:nil cell:PSSwitchCell edit:nil];
    [enabled setProperty:@"Enabled" forKey:@"key"];
    [enabled setProperty:PggPrefsPath forKey:@"defaults"];
    [enabled setProperty:@NO forKey:@"default"];
    [specifiers addObject:enabled];

    [specifiers addObject:[self group:@"头像素材库" footer:@"导入图片、GIF 或视频；素材只保存在本机。选择素材会立即设为当前头像并启用替换。视频按帧读取，GIF 可调整播放帧率。"]];
    [specifiers addObject:[self button:@"＋　从照片图库导入" action:@"import" value:nil]];
    [specifiers addObject:[self button:@"素材库管理与选择" action:@"library" value:nil]];

    PSSpecifier *fps = [PSSpecifier preferenceSpecifierNamed:@"GIF 播放帧率" target:self set:@selector(savePreferenceValue:specifier:) get:@selector(readPreferenceValue:) detail:nil cell:PSSliderCell edit:nil];
    [fps setProperty:@"FPS" forKey:@"key"];
    [fps setProperty:@1 forKey:@"min"];
    [fps setProperty:@20 forKey:@"max"];
    [fps setProperty:@8 forKey:@"default"];
    [specifiers addObject:fps];

    [specifiers addObject:[self group:@"功能恢复候选" footer:@"1.0.8 候选：已恢复图片/GIF/视频与本机素材库，设置页和注入库均包含 arm64 + arm64e。已使用 macOS/Xcode 工具链打包；仍需在你的 iPhone 14 Pro / iOS 16.3 / RootHide 上实测确认。"]];
    [specifiers addObject:[self group:@"兼容范围" footer:@"构建目标为 iOS 15.0–17.3.1，arm64 / arm64e。Apple ID 设置顶部是私有界面；系统版本与机型间结构可能不同，当前未逐机型实测，因此不代表已验证覆盖所有设备。"]];
    [specifiers addObject:[self group:@"同步范围（重要）" footer:@"此插件仅在本机设置 App 的 Apple ID 顶部区域替换显示头像，不会改写 Apple Account / iCloud 云端资料，不会同步到其他设备或第三方 App。苹果未公开提供设置动态视频/GIF头像的云端接口；如需正式更新 Apple ID 云头像，请在系统 Apple Account 设置中使用苹果官方照片选项。"]];
    [specifiers addObject:[self group:@"商城 · 头像精选" footer:nil]];
    [specifiers addObject:[self button:@"夜色心动　·　用户提供照片" action:@"storefront" value:nil]];
    [specifiers addObject:[self group:@"夜色心动" footer:@"夜色心动 · 用户提供的照片素材示例。此处仅为本地界面展示，不代表照片人物的真实身份；无付费或联网功能。"]];

    [specifiers addObject:[self group:@"恢复" footer:@"关闭替换会恢复原头像显示。可移除已导入文件并清空当前选择。"]];
    [specifiers addObject:[self button:@"恢复默认头像（关闭替换）" action:@"restore" value:nil]];
    [specifiers addObject:[self button:@"清空素材库…" action:@"clearLibrary" value:nil]];
    _specifiers = specifiers;
    return _specifiers;
}

- (void)reloadSpecifiers {
    _specifiers = nil;
    [super reloadSpecifiers];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    PSSpecifier *specifier = [self specifierAtIndex:[self indexForIndexPath:indexPath]];
    NSString *action = [specifier propertyForKey:@"pggAction"];
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (action.length) {
        if ([action isEqualToString:@"import"]) [self presentImporter];
        else if ([action isEqualToString:@"library"]) [self presentLibrary];
        else if ([action isEqualToString:@"storefront"]) [self selectStorefrontPhoto];
        else if ([action isEqualToString:@"restore"]) [self saveValues:@{@"Enabled": @NO, @"PlaybackMode": @"still", @"MediaPath": @""}];
        else if ([action isEqualToString:@"clearLibrary"]) [self confirmClearLibrary];
        return;
    }
    [super tableView:tableView didSelectRowAtIndexPath:indexPath];
}

- (void)presentImporter {
    if (@available(iOS 14.0, *)) {
        PHPickerConfiguration *configuration = [[PHPickerConfiguration alloc] init];
        configuration.filter = [PHPickerFilter anyFilterMatchingSubfilters:@[PHPickerFilter.imagesFilter, PHPickerFilter.videosFilter]];
        configuration.selectionLimit = 1;
        configuration.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCurrent;
        PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:configuration];
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
    } else {
        [self showMessage:@"需要 iOS 14 或更新版本的系统照片选择器。" title:@"无法导入"];
    }
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results API_AVAILABLE(ios(14.0)) {
    [picker dismissViewControllerAnimated:YES completion:nil];
    PHPickerResult *result = results.firstObject;
    if (!result) return;
    NSItemProvider *provider = result.itemProvider;
    NSString *identifier = [self preferredIdentifierForProvider:provider];
    if (!identifier) {
        [self showMessage:@"此项目不是受支持的图片、GIF 或视频格式。" title:@"无法导入"];
        return;
    }
    NSString *extension = [self extensionForIdentifier:identifier provider:provider];
    if (@available(iOS 14.0, *)) { if (!extension.length) extension = [UTType typeWithIdentifier:identifier].preferredFilenameExtension.lowercaseString; }
    if (!extension.length) extension = [self isVideoIdentifier:identifier extension:nil] ? @"mov" : @"jpg";
    NSString *name = [NSString stringWithFormat:@"%@.%@", NSUUID.UUID.UUIDString, extension];
    self.pendingImportName = name;
    [provider loadFileRepresentationForTypeIdentifier:identifier completionHandler:^(NSURL *temporaryURL, NSError *error) {
        if (!temporaryURL || error) {
            dispatch_async(dispatch_get_main_queue(), ^{ [self finishImportWithError:error ?: [NSError errorWithDomain:@"PggAvatarReplace" code:1 userInfo:nil]]; });
            return;
        }
        NSError *copyError = nil;
        BOOL isVideo = [self isVideoIdentifier:identifier extension:extension];
        NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:temporaryURL.path error:&copyError];
        unsigned long long size = [attributes[NSFileSize] unsignedLongLongValue];
        NSUInteger limit = isVideo ? PggVideoLimit : PggImageLimit;
        NSString *destination = [PggLibraryDirectory stringByAppendingPathComponent:name];
        if (!copyError && size > limit) copyError = [NSError errorWithDomain:@"PggAvatarReplace" code:2 userInfo:@{NSLocalizedDescriptionKey: isVideo ? @"视频不能超过 64 MiB。" : @"图片/GIF 不能超过 50 MiB。"}];
        if (!copyError && ![self validateMediaAtURL:temporaryURL video:isVideo error:&copyError]) { }
        if (!copyError && ![[NSFileManager defaultManager] createDirectoryAtPath:PggLibraryDirectory withIntermediateDirectories:YES attributes:nil error:&copyError]) { }
        // loadFileRepresentation URLs are temporary: copy before returning from this completion.
        if (!copyError && ![[NSFileManager defaultManager] copyItemAtURL:temporaryURL toURL:[NSURL fileURLWithPath:destination] error:&copyError]) { }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (copyError) { [[NSFileManager defaultManager] removeItemAtPath:destination error:nil]; [self finishImportWithError:copyError]; return; }
            [self registerImportedFile:name displayName:[self displayNameForExtension:extension] mode:[self modeForIdentifier:identifier extension:extension]];
        });
    }];
}

- (NSString *)preferredIdentifierForProvider:(NSItemProvider *)provider {
    NSArray *identifiers = provider.registeredTypeIdentifiers;
    for (NSString *identifier in identifiers) if ([identifier.lowercaseString containsString:@"gif"]) return identifier;
    for (NSString *identifier in identifiers) if ([self isVideoIdentifier:identifier extension:nil]) return identifier;
    for (NSString *identifier in identifiers) if ([self isImageIdentifier:identifier]) return identifier;
    return nil;
}

- (BOOL)isVideoIdentifier:(NSString *)identifier extension:(NSString *)extension {
    NSString *ext = extension.lowercaseString;
    if ([@[@"mov", @"mp4", @"m4v", @"3gp"] containsObject:ext]) return YES;
    if (@available(iOS 14.0, *)) {
        UTType *type = [UTType typeWithIdentifier:identifier];
        if (type && ([type conformsToType:UTTypeMovie] || [type conformsToType:UTTypeVideo])) return YES;
    }
    NSString *value = identifier.lowercaseString;
    return [value containsString:@"movie"] || [value containsString:@"video"] || [value containsString:@"mpeg-4"] || [value containsString:@"quicktime"];
}

- (BOOL)isImageIdentifier:(NSString *)identifier {
    if (@available(iOS 14.0, *)) {
        UTType *type = [UTType typeWithIdentifier:identifier];
        if (type && [type conformsToType:UTTypeImage]) return YES;
    }
    NSString *value = identifier.lowercaseString;
    return [value containsString:@"image"] || [value containsString:@"jpeg"] || [value containsString:@"jpg"] || [value containsString:@"png"] || [value containsString:@"gif"] || [value containsString:@"heic"] || [value containsString:@"tiff"];
}

- (NSString *)extensionForIdentifier:(NSString *)identifier provider:(NSItemProvider *)provider {
    NSString *extension = [provider suggestedName].pathExtension.lowercaseString;
    if (extension.length) return extension;
    NSString *type = identifier.lowercaseString;
    if ([type containsString:@"gif"]) return @"gif";
    if ([type containsString:@"mpeg-4"] || [type containsString:@"mp4"]) return @"mp4";
    if ([type containsString:@"quicktime"] || [type containsString:@"movie"] || [type containsString:@"video"]) return @"mov";
    if ([type containsString:@"png"]) return @"png";
    if ([type containsString:@"heic"]) return @"heic";
    return @"jpg";
}

- (NSString *)modeForIdentifier:(NSString *)identifier extension:(NSString *)extension {
    if ([extension.lowercaseString isEqualToString:@"gif"] || [identifier.lowercaseString containsString:@"gif"]) return @"gif";
    return [self isVideoIdentifier:identifier extension:extension] ? @"video" : @"still";
}

- (NSString *)displayNameForExtension:(NSString *)extension {
    NSString *kind = [extension.lowercaseString isEqualToString:@"gif"] ? @"GIF" : (([@[@"mov", @"mp4", @"m4v"] containsObject:extension.lowercaseString]) ? @"视频" : @"图片");
    return [NSString stringWithFormat:@"%@ · %@", kind, [NSDateFormatter localizedStringFromDate:NSDate.date dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterShortStyle]];
}

- (BOOL)validateMediaAtURL:(NSURL *)url video:(BOOL)video error:(NSError **)error {
    if (video) {
        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
        if (![asset tracksWithMediaType:AVMediaTypeVideo].count) {
            if (error) *error = [NSError errorWithDomain:@"PggAvatarReplace" code:3 userInfo:@{NSLocalizedDescriptionKey: @"无法读取视频画面，请选择有效的视频文件。"}];
            return NO;
        }
        return YES;
    }
    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL);
    BOOL valid = source && CGImageSourceGetCount(source) > 0;
    if (source) CFRelease(source);
    if (!valid && error) *error = [NSError errorWithDomain:@"PggAvatarReplace" code:4 userInfo:@{NSLocalizedDescriptionKey: @"无法读取图片内容。请重新选择图片或 GIF。"}];
    return valid;
}

- (void)registerImportedFile:(NSString *)filename displayName:(NSString *)displayName mode:(NSString *)mode {
    NSString *identifier = NSUUID.UUID.UUIDString;
    NSDictionary *item = @{@"id": identifier, @"file": filename, @"name": displayName, @"mode": mode, @"added": @([NSDate.date timeIntervalSince1970])};
    NSMutableArray *items = [[self libraryItems] mutableCopy];
    [items insertObject:item atIndex:0];
    NSError *writeError = nil;
    if (![self writeLibraryItems:items error:&writeError]) {
        [[NSFileManager defaultManager] removeItemAtPath:[PggLibraryDirectory stringByAppendingPathComponent:filename] error:nil];
        [self finishImportWithError:writeError ?: [NSError errorWithDomain:@"PggAvatarReplace" code:11 userInfo:nil]];
        return;
    }
    NSString *path = [PggLibraryDirectory stringByAppendingPathComponent:filename];
    [self saveValues:@{@"MediaPath": path, @"PlaybackMode": mode, @"Enabled": @YES}];
    self.pendingImportName = nil;
    [self reloadSpecifiers];
}

- (void)finishImportWithError:(NSError *)error {
    self.pendingImportName = nil;
    [self showMessage:error.localizedDescription ?: @"请重试。" title:@"导入失败"];
}

- (void)presentLibrary {
    NSArray *storedItems = [self libraryItems];
    if (self.libraryIndexUnreadable) { [self showMessage:@"素材库索引无法完整读取；当前不显示不可靠条目，也不会覆盖原文件。请备份后修复 library.plist。" title:@"素材库读取失败"]; return; }
    NSMutableArray *resolved = [NSMutableArray array];
    for (NSDictionary *item in storedItems) { NSMutableDictionary *row = [item mutableCopy]; row[@"resolvedPath"] = [self absolutePathForItem:item] ?: @""; [resolved addObject:row]; }
    PggMediaLibraryController *library = [PggMediaLibraryController new];
    library.items = resolved;
    library.activePath = [self settings][@"MediaPath"] ?: @"";
    __weak typeof(self) weakSelf = self;
    library.onSelect = ^(NSDictionary *item) { [weakSelf dismissViewControllerAnimated:YES completion:^{ [weakSelf activateItem:item]; }]; };
    library.onDelete = ^(NSDictionary *item) { [weakSelf deleteItem:item]; [weakSelf dismissViewControllerAnimated:YES completion:^{ [weakSelf presentLibrary]; }]; };
    library.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(closeLibrary)];
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:library];
    navigation.modalPresentationStyle = UIModalPresentationFormSheet;
    [self presentViewController:navigation animated:YES completion:nil];
}

- (void)closeLibrary { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)activateItem:(NSDictionary *)item {
    NSString *path = [self absolutePathForItem:item];
    if (!path || ![[NSFileManager defaultManager] fileExistsAtPath:path]) { [self showMessage:@"此素材文件已不存在，可从素材库管理中移除。" title:@"素材不可用"]; return; }
    [self saveValues:@{@"MediaPath": path, @"PlaybackMode": item[@"mode"] ?: @"still", @"Enabled": @YES}];
}

- (void)deleteItem:(NSDictionary *)item {
    NSString *path = [self absolutePathForItem:item];
    BOOL isActive = [path isEqualToString:[self settings][@"MediaPath"]];
    NSMutableArray *items = [[self libraryItems] mutableCopy];
    [items filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *candidate, __unused NSDictionary *bindings) { return ![candidate[@"id"] isEqual:item[@"id"]]; }]];
    NSError *writeError = nil;
    if (![self writeLibraryItems:items error:&writeError]) { [self showMessage:writeError.localizedDescription ?: @"素材索引写入失败。" title:@"删除失败"]; return; }
    if (path) { NSError *removeError = nil; if (![[NSFileManager defaultManager] removeItemAtPath:path error:&removeError] && removeError.code != NSFileNoSuchFileError) [self showMessage:removeError.localizedDescription title:@"文件删除失败"]; }
    if (isActive) [self saveValues:@{@"Enabled": @NO, @"MediaPath": @"", @"PlaybackMode": @"still"}];
    [self reloadSpecifiers];
}

- (void)confirmClearLibrary {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"清空素材库？" message:@"将删除所有导入的本机素材并关闭头像替换。此操作无法撤销。" preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"清空并恢复默认" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        NSArray *items = [self libraryItems];
        NSError *writeError = nil;
        if (![self writeLibraryItems:@[] error:&writeError]) { [self showMessage:writeError.localizedDescription ?: @"无法更新素材库索引。原素材未清理。" title:@"清空失败"]; return; }
        for (NSDictionary *item in items) { NSString *path = [self absolutePathForItem:item]; if (path) { NSError *removeError = nil; if (![[NSFileManager defaultManager] removeItemAtPath:path error:&removeError] && removeError.code != NSFileNoSuchFileError) [self showMessage:removeError.localizedDescription title:@"部分文件未删除"]; } }
        [self saveValues:@{@"Enabled": @NO, @"MediaPath": @"", @"PlaybackMode": @"still"}];
        [self reloadSpecifiers];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)selectStorefrontPhoto {
    NSBundle *bundle = [NSBundle bundleForClass:self.class];
    NSString *source = [bundle pathForResource:@"avatar" ofType:@"png"];
    if (!source) { [self showMessage:@"随设置面板附带的头像素材未找到。" title:@"示例不可用"]; return; }
    NSString *filename = @"storefront-avatar.png";
    NSString *destination = [PggLibraryDirectory stringByAppendingPathComponent:filename];
    NSError *error = nil;
    [[NSFileManager defaultManager] createDirectoryAtPath:PggLibraryDirectory withIntermediateDirectories:YES attributes:nil error:&error];
    if (!error && ![[NSFileManager defaultManager] fileExistsAtPath:destination]) [[NSFileManager defaultManager] copyItemAtPath:source toPath:destination error:&error];
    if (error) { [self showMessage:error.localizedDescription title:@"无法使用示例"]; return; }
    NSDictionary *item = @{@"id": @"storefront-avatar", @"file": filename, @"name": @"夜色心动 · 用户提供照片", @"mode": @"still", @"added": @([NSDate.date timeIntervalSince1970])};
    NSMutableArray *items = [[self libraryItems] mutableCopy];
    [items filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *candidate, __unused NSDictionary *bindings) { return ![candidate[@"id"] isEqual:item[@"id"]]; }]];
    [items insertObject:item atIndex:0];
    NSError *indexError = nil;
    if (![self writeLibraryItems:items error:&indexError]) { [self showMessage:indexError.localizedDescription ?: @"素材库索引写入失败。" title:@"无法使用示例"]; return; }
    [self saveValues:@{@"Enabled": @YES, @"MediaPath": destination, @"PlaybackMode": @"still"}];
    [self reloadSpecifiers];
}

- (void)showMessage:(NSString *)message title:(NSString *)title {
    dispatch_async(dispatch_get_main_queue(), ^{
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        if (self.view.window) [self presentViewController:alert animated:YES completion:nil];
    });
}

@end
