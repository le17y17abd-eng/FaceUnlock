
ARCHS = arm64
TARGET = iphone:clang:15.6:15.0

THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = FaceUnlockSpringBoard

FaceUnlockSpringBoard_FILES = Tweak.xm
FaceUnlockSpringBoard_FRAMEWORKS = UIKit Foundation
FaceUnlockSpringBoard_CFLAGS = -fobjc-arc

include $(THEOS_MAKE_PATH)/tweak.mk

