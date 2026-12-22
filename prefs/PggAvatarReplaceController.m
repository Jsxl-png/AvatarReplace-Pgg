#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>

@interface PggAvatarReplaceController : PSListController
@end

@implementation PggAvatarReplaceController

- (NSArray *)specifiers {
    if (_specifiers) return _specifiers;
    NSMutableArray *items = [NSMutableArray array];
    PSSpecifier *group = [PSSpecifier groupSpecifierWithName:@"设置头像替换 · Pgg"];
    [group setProperty:@"此诊断版本仅用于确认设置面板能否打开；头像运行时和素材库暂未启用。" forKey:@"footerText"];
    [items addObject:group];
    PSSpecifier *compat = [PSSpecifier groupSpecifierWithName:@"兼容范围"];
    [compat setProperty:@"目标 iOS 15.0–17.3.1；尚未在此设备验证。" forKey:@"footerText"];
    [items addObject:compat];
    _specifiers = items;
    return _specifiers;
}

@end
