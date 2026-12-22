#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>

@interface PggAvatarReplaceController : PSListController
@end

@implementation PggAvatarReplaceController
- (NSArray *)specifiers {
    if (_specifiers) return _specifiers;
    NSMutableArray *items = [NSMutableArray array];
    [items addObject:[PSSpecifier groupSpecifierWithName:@"设置头像替换 · Pgg"]];
    PSSpecifier *status = [PSSpecifier preferenceSpecifierNamed:@"分阶段诊断：核心页面已加载" target:nil set:nil get:nil detail:nil cell:PSStaticTextCell edit:nil];
    [status setProperty:@"当前版本不包含素材库、照片导入或头像替换运行时。" forKey:@"label"];
    [items addObject:status];
    _specifiers = items;
    return _specifiers;
}
@end
