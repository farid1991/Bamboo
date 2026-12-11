# Pinned to the iOS 10.3 SDK because newer SDKs no longer support armv7.
# If you don't have it, check $THEOS/sdks and set the newest SDK that is 10.x or lower.
TARGET := iphone:clang:10.3:6.0
ARCHS = armv7
INSTALL_TARGET_PROCESSES = Bamboo

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = Bamboo

# unarr (LGPL) reads RAR. Only its common/ and rar/ folders are built; copy them, unarr.h and
# COPYING from https://github.com/selmf/unarr into ThirdParty/unarr (see README).
UNARR_DIR = ThirdParty/unarr
UNARR_FILES = $(wildcard $(UNARR_DIR)/common/*.c) $(wildcard $(UNARR_DIR)/rar/*.c) $(wildcard $(UNARR_DIR)/lzmasdk/*.c) $(wildcard $(UNARR_DIR)/_7z/*.c) $(wildcard $(UNARR_DIR)/_7z/*.c)
Bamboo_FILES = $(wildcard Sources/*.m) $(UNARR_FILES)
# Third-party C is built without warnings so -Werror cannot break the build.
$(foreach f,$(UNARR_FILES),$(eval $(f)_CFLAGS = -w -DHAVE_7Z))
Bamboo_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore ImageIO
Bamboo_LIBRARIES = z
# The SDK's armv7 stubs lack a few symbols (objc_msgSend_stret, SjLj unwind helpers)
# that iOS provides at runtime, so resolve them when the app launches.
Bamboo_LDFLAGS = -Wl,-undefined,dynamic_lookup
# Newer-than-iOS-6 APIs are guarded at runtime with respondsToSelector:, which clang cannot see,
# so keep its availability warnings from being fatal (Theos builds with -Werror).
Bamboo_CFLAGS = -fobjc-arc -I$(UNARR_DIR) -Wno-error=unguarded-availability -Wno-unguarded-availability

include $(THEOS_MAKE_PATH)/application.mk
