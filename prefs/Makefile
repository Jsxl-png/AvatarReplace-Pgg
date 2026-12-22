ARCHS = arm64 arm64e
include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = PggAvatarReplace
PggAvatarReplace_FILES = PggAvatarReplaceController.m
PggAvatarReplace_INFO_PLIST = Info.plist
PggAvatarReplace_INSTALL_PATH = /Library/PreferenceBundles
PggAvatarReplace_FRAMEWORKS = UIKit Photos AVFoundation UniformTypeIdentifiers
PggAvatarReplace_PRIVATE_FRAMEWORKS = Preferences
PggAvatarReplace_RESOURCE_FILES = avatar.png Info.plist
PggAvatarReplace_CFLAGS = -fobjc-arc
PggAvatarReplace_LDFLAGS = -undefined dynamic_lookup

include $(THEOS_MAKE_PATH)/bundle.mk
