#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>

@interface PggAvatarReplaceController : PSListController
@end

@implementation PggAvatarReplaceController
- (NSArray *)specifiers {
    if (_specifiers) return _specifiers;
    PSSpecifier *group = [PSSpecifier groupSpecifierWithName:@"设置头像替换 · Pgg"];
    [group setProperty:@"诊断候选：仅验证设置面板加载。头像替换、素材库、导入和动画暂未启用。" forKey:@"footerText"];
    _specifiers = @[group];
    return _specifiers;
}
@end
