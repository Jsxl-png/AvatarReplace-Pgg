#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <UIKit/UIKit.h>
#import <Photos/Photos.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface PggAvatarReplaceController : PSListController <UIImagePickerControllerDelegate,UINavigationControllerDelegate>
@end
@implementation PggAvatarReplaceController
static NSString *const PrefPath=@"/var/mobile/Library/Preferences/com.pgg.avatarreplace.plist";
- (NSMutableDictionary *)settings { NSMutableDictionary *d=[NSMutableDictionary dictionaryWithContentsOfFile:PrefPath]; return d ?: [NSMutableDictionary dictionary]; }
- (void)saveKey:(NSString *)key value:(id)value { NSMutableDictionary *d=[self settings]; d[key]=value; [d writeToFile:PrefPath atomically:YES]; CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),CFSTR("com.pgg.avatarreplace/preferences.changed"),NULL,NULL,YES); }
- (NSArray *)specifiers {
 if (!_specifiers) {
  NSMutableArray *s=[NSMutableArray array];
  [s addObject:[PSSpecifier groupSpecifierWithName:@"设置头像替换 · Pgg"]];
  PSSpecifier *on=[PSSpecifier preferenceSpecifierNamed:@"启用动态头像" target:self set:@selector(setPreferenceValue:specifier:) get:@selector(readPreferenceValue:) detail:nil cell:PSSwitchCell edit:nil]; [on setProperty:@"Enabled" forKey:@"key"]; [on setProperty:PrefPath forKey:@"defaults"]; [s addObject:on];
  [s addObject:[PSSpecifier groupSpecifierWithName:@"头像素材库" footerText:@"支持静态图片、GIF动画与视频。视频将实时抽取画面作为头像；素材仅保存在本机。建议选择方形、清晰且合规的图片。"]];
  [s addObject:[PSSpecifier preferenceSpecifierNamed:@"从相册导入图片 / GIF / 视频" target:self set:nil get:nil detail:nil cell:PSButtonCell edit:nil]];
  PSSpecifier *fps=[PSSpecifier preferenceSpecifierNamed:@"GIF刷新帧率" target:self set:@selector(setPreferenceValue:specifier:) get:@selector(readPreferenceValue:) detail:nil cell:PSSliderCell edit:nil]; [fps setProperty:@"FPS" forKey:@"key"]; [fps setProperty:@1 forKey:@"min"] ; [fps setProperty:@20 forKey:@"max"]; [fps setProperty:@8 forKey:@"default"]; [s addObject:fps];
  [s addObject:[PSSpecifier groupSpecifierWithName:@"商城 · 头像精选"]];
  PSSpecifier *shop=[PSSpecifier preferenceSpecifierNamed:@"海风午后 · 林知夏" target:self set:nil get:nil detail:nil cell:PSButtonCell edit:nil]; [shop setProperty:@"shop" forKey:@"action"]; [s addObject:shop];
  [s addObject:[PSSpecifier groupSpecifierWithName:@"商城详情（原创虚构角色）" footerText:@"林知夏｜原创虚构成年女性角色。清爽海风主题，短发、柔和光线与浅蓝配色，适配 Apple ID 圆形头像。此为本地演示素材，不代表真实人物；无付费、联网或账号功能。"]];
  [s addObject:[PSSpecifier preferenceSpecifierNamed:@"使用商城示例头像" target:self set:nil get:nil detail:nil cell:PSButtonCell edit:nil]];
  PSSpecifier *reset=[PSSpecifier preferenceSpecifierNamed:@"恢复默认头像" target:self set:nil get:nil detail:nil cell:PSButtonCell edit:nil]; [reset setProperty:@"reset" forKey:@"action"]; [s addObject:reset];
  _specifiers=s;
 }
 return _specifiers;
}
- (id)readPreferenceValue:(PSSpecifier *)specifier { return [self settings][[specifier propertyForKey:@"key"]] ?: [specifier propertyForKey:@"default"] ?: @NO; }
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier { [self saveKey:[specifier propertyForKey:@"key"] value:value]; }
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath { [super tableView:tableView didSelectRowAtIndexPath:indexPath]; PSSpecifier *sp=[self specifierAtIndex:[self indexForIndexPath:indexPath]]; NSString *a=[sp propertyForKey:@"action"]; if ([a isEqual:@"reset"]) { [self saveKey:@"Enabled" value:@NO]; [self saveKey:@"MediaPath" value:@""]; [self saveKey:@"PlaybackMode" value:@"still"]; [tableView deselectRowAtIndexPath:indexPath animated:YES]; return; }
  if ([sp.name containsString:@"导入"]) { UIImagePickerController *p=[UIImagePickerController new]; p.sourceType=UIImagePickerControllerSourceTypePhotoLibrary; p.mediaTypes=@[@"public.image",@"public.movie"]; p.delegate=self; [self.navigationController presentViewController:p animated:YES completion:nil]; }
  else if ([sp.name containsString:@"商城示例"]) { [self saveKey:@"MediaPath" value:@"/Library/PreferenceBundles/PggAvatarReplace.bundle/avatar.jpg"]; [self saveKey:@"PlaybackMode" value:@"still"]; [self saveKey:@"Enabled" value:@YES]; }
  [tableView deselectRowAtIndexPath:indexPath animated:YES];
}
- (void)imagePickerController:(UIImagePickerController *)picker didFinishPickingMediaWithInfo:(NSDictionary<UIImagePickerControllerInfoKey,id> *)info {
 NSURL *url=info[UIImagePickerControllerImageURL]; NSString *type=info[UIImagePickerControllerMediaType]; NSString *mode=[type containsString:@"movie"]?@"video":@"still";
 if (!url) { UIImage *im=info[UIImagePickerControllerOriginalImage]; NSData *data=UIImageJPEGRepresentation(im,0.95); NSString *dst=@"/var/mobile/Library/Application Support/PggAvatarReplace/avatar.jpg"; [[NSFileManager defaultManager] createDirectoryAtPath:[dst stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:nil]; [data writeToFile:dst atomically:YES]; url=[NSURL fileURLWithPath:dst]; mode=@"still"; }
 else { NSString *dst=[@"/var/mobile/Library/Application Support/PggAvatarReplace" stringByAppendingPathComponent:url.lastPathComponent]; [[NSFileManager defaultManager] createDirectoryAtPath:[dst stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:nil]; [[NSFileManager defaultManager] removeItemAtPath:dst error:nil]; [[NSFileManager defaultManager] copyItemAtURL:url toURL:[NSURL fileURLWithPath:dst] error:nil]; url=[NSURL fileURLWithPath:dst]; if ([url.pathExtension.lowercaseString isEqual:@"gif"]) mode=@"gif"; }
 [self saveKey:@"MediaPath" value:url.path]; [self saveKey:@"PlaybackMode" value:mode]; [self saveKey:@"Enabled" value:@YES]; [picker dismissViewControllerAnimated:YES completion:nil];
}
- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker { [picker dismissViewControllerAnimated:YES completion:nil]; }
@end
