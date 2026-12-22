# 设置头像替换（Pgg）

一个针对越狱 iOS「设置」顶部 Apple ID 账户头像的 Theos 插件。参考用户提供的视频制作设置面板：启用开关、相册导入、GIF 帧率、素材来源说明、商城示例与恢复默认。

## 功能
- 静态图片、GIF（按可配置帧率更新）和视频（抽帧显示）作为账户头像。
- 本地素材库：从系统照片选择器导入，文件复制到 `/var/mobile/Library/Application Support/PggAvatarReplace/`。
- 中文商城示例「夜色心动 · 林知夏」：使用用户提供的照片作为本机展示图；角色名仅为界面文案示例，不推断或声称照片人物身份。免费离线演示，无购买/联网功能。
- 仅在 Preferences 进程内尝试定位账户区域；不修改 Apple ID 数据或账户服务。

## 安装 / 构建
目标：iOS 15.0–17.3.1，arm64/arm64e；Theos 构建 Rootless 与 RootHide 两种 DEB。GitHub Actions 在 tag 上分别生成双包并作为 artifact 保存。

## 兼容性目标
构建目标限定为 iOS 15.0–17.3.1，arm64 / arm64e；DEB 依赖元数据也限制在此系统版本区间。苹果设置属于私有 UI，版本与机型的 Apple ID 顶部视图实现可能不同。我们不能在没有逐机型真机测试前承诺“全设备全机型”均能显示；请把上述范围理解为目标兼容区间，不是完整验证声明。

1.1.4 点击崩溃修正版：先由插件处理带 `pggAction` 的自定义按钮，避免提前调用 PSListController 对自定义按钮执行详情控制器路由；只有非自定义行才交给 super。根据 2026-12-22 用户 Preferences 崩溃栈（PSListController controllerForSpecifier → tableView:didSelectRowAtIndexPath）提出此修复。注入运行时仍为 no-op；已重新进行 Rootless/RootHide 双架构 CI。等待设备复测，尚未确认修复。

## 1.1.3 分阶段恢复候选
1.1.3 恢复完整设置 UI，但用户再次反馈点击条目闪退。随后提供的 iOS 16.3 Preferences 日志显示 SIGABRT / Objective-C forwarding 异常，触发路径在用户选择 table row 时经过 PSListController 的 controllerForSpecifier。日志没有包含可读 exception reason，因此不能百分之百确认具体 selector；当前最小修复是让自定义行在调用 super 之前由插件处理。
## 1.0.9 full-function recovery candidate
1.0.9 恢复图片/GIF/视频和本机素材库，使用 macOS/Xcode 工具链，Rootless/RootHide CI 通过，双包内 dylib 和 preference executable 均有 arm64 + arm64e；未出现 incompatible arm64e ABI compiler 警告。但用户随后录屏仍显示点击后回到桌面，所以该版**不得视为修复或推荐继续安装**。具体本机崩溃点目前无新日志。

## 历史兼容修正
## 1.0.7 architecture candidate
1.0.7 恢复双架构并只提供最小诊断面板，运行时关闭。后续截图证明 1.0.6 的设置面板缺少 arm64e，1.0.7 的页面/运行时已改为 1.0.8 候选继续验证。

## 1.0.6 bundle-crash candidate
最新日志显示插件项点击后闪退，加载的是 preference bundle；1.0.6 以 arm64-only 构建。RootHide 在 arm64e 设备不接受该 bundle slice，见用户后续截图。**不要在该设备继续使用 1.0.6；此候选有架构缺失，页面不能打开。**

## 1.0.5 安全候选说明
1.0.3 的 RootHide / iOS 16.3 崩溃日志显示 Preferences 在 dyld 加载 tweak 时、Objective-C `readClass/map_images` 阶段出错。对应 1.0.3 CI 同时对 arm64e 目标对象报告 `incompatible arm64e ABI compiler` 警告。1.0.5 暂停 runtime hook，但 prefs 子工程仍生成了 arm64e slice，所以用户点插件后仍可能崩溃；头像替换功能也暂时关闭。1.0.8 以 Apple 工具链、双架构和最小回归检查恢复完整功能。

## 同步范围
## 同步范围
本插件仅在本机「设置」App 的 Apple ID 顶部区域替换显示头像；不会写入 Apple Account/iCloud 云端资料，也不会同步到其他设备或第三方 App。Apple 没有公开的云端动态 GIF/视频头像接口。需要正式更改云端 Apple ID 头像时，请通过系统 Apple Account 设置中的官方照片功能操作。

## 重要限制
Apple 设置属于私有 UI，Apple 未提供头像替换 API。系统版本、语言及设备之间的视图结构会变化。当前定位逻辑是启发式尝试，不能承诺对所有版本/机型有效；尚未真机视觉验收。视频抽帧耗电且受媒体格式限制；首次选取 GIF 时系统照片选择器可能导出为静态图。请先备份并在测试设备使用。卸载插件并重启 Preferences 可撤销。

作者：Pgg。商城角色为虚构原创插画，不是现实人物。
