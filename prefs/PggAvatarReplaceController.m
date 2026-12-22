#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <PhotosUI/PhotosUI.h>
#import <UIKit/UIKit.h>

static NSString * const PggDiagnosticPrefsPath = @"/var/mobile/Library/Preferences/com.pgg.avatarreplace.plist";

@interface PggAvatarReplaceController : PSListController <PHPickerViewControllerDelegate>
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
    _specifiers = items;
    return _specifiers;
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
    if ([action isEqualToString:@"diagnosticPicker"]) {
        [tableView deselectRowAtIndexPath:indexPath animated:YES];
        if (self.presentedViewController) return;
        PHPickerConfiguration *configuration = [[PHPickerConfiguration alloc] init];
        configuration.filter = [PHPickerFilter anyFilterMatchingSubfilters:@[PHPickerFilter.imagesFilter, PHPickerFilter.videosFilter]];
        configuration.selectionLimit = 1;
        PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:configuration];
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
        return;
    }
    [super tableView:tableView didSelectRowAtIndexPath:indexPath];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results API_AVAILABLE(ios(14.0)) {
    PHPickerResult *result = results.firstObject;
    NSItemProvider *provider = result.itemProvider;
    [picker dismissViewControllerAnimated:YES completion:^{
        if (!result) {
            [self showDiagnosticResult:@"已取消选择，正常返回设置页。" title:@"选择器测试完成"];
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
