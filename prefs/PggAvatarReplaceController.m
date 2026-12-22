#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>

static NSString * const PggDiagnosticPrefsPath = @"/var/mobile/Library/Preferences/com.pgg.avatarreplace.plist";

@interface PggAvatarReplaceController : PSListController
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
    _specifiers = items;
    return _specifiers;
}

- (id)readDiagnosticValue:(PSSpecifier *)specifier {
    NSDictionary *values = [NSDictionary dictionaryWithContentsOfFile:PggDiagnosticPrefsPath];
    id value = values[[specifier propertyForKey:@"key"]];
    return [value respondsToSelector:@selector(boolValue)] ? value : @NO;
}

- (void)setDiagnosticValue:(id)value specifier:(PSSpecifier *)specifier {
    NSMutableDictionary *values = [[NSDictionary dictionaryWithContentsOfFile:PggDiagnosticPrefsPath] mutableCopy] ?: [NSMutableDictionary dictionary];
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key.length) return;
    values[key] = @([value respondsToSelector:@selector(boolValue)] && [value boolValue]);
    [values writeToFile:PggDiagnosticPrefsPath atomically:YES];
}
@end
