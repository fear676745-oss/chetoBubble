export TARGET = iphone:clang:16.5:15.0
export ARCHS = arm64 arm64e
export FINALPACKAGE = 1
export OPTFLAGS = -O3 -ffast-math -fvisibility=hidden -fno-exceptions -fno-rtti

include $(THEOS)/makefiles/common.mk

LIBRARY_NAME = PoolCheat
PoolCheat_FILES = PoolCheat.mm Deps/fishhook.c
PoolCheat_FRAMEWORKS = UIKit Foundation QuartzCore CoreGraphics ReplayKit AdSupport
PoolCheat_CFLAGS = -fobjc-arc -IDeps -I$(DOBBY)/src -std=c++17
PoolCheat_LDFLAGS = -Wl,-dead_strip -Wl,-S -L$(DOBBY)/build -ldobby
PoolCheat_INSTALL_PATH = /Library/MobileSubstrate/DynamicLibraries

include $(THEOS_MAKE_PATH)/library.mk