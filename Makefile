ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:15.0
INSTALL_TARGET_PROCESSES = Preferences

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = PggAvatarReplace
PggAvatarReplace_FILES = Tweak.xm
PggAvatarReplace_CFLAGS = -fobjc-arc
PggAvatarReplace_FRAMEWORKS = UIKit AVFoundation
PggAvatarReplace_PLIST_FILES = PggAvatarReplace.plist

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
