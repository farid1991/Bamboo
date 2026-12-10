# Pinned to the iOS 10.3 SDK because newer SDKs no longer support armv7.
# If you don't have it, check $THEOS/sdks and set the newest SDK that is 10.x or lower.
TARGET := iphone:clang:10.3:6.0
ARCHS = armv7
INSTALL_TARGET_PROCESSES = Bamboo

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = Bamboo

Bamboo_FILES = main.m AppDelegate.m CBZArchive.m ProgressStore.m BBAlert.m \
	Theme.m Icons.m LibraryItem.m LibraryStore.m CoverLoader.m LibraryCell.m \
	LibraryViewController.m ReaderViewController.m ComicPageViewController.m
Bamboo_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore ImageIO
Bamboo_LIBRARIES = z
# The SDK's armv7 stubs lack a few symbols (objc_msgSend_stret, SjLj unwind helpers)
# that iOS provides at runtime, so resolve them when the app launches.
Bamboo_LDFLAGS = -Wl,-undefined,dynamic_lookup
# -Wpartial-availability flags every API newer than the deployment target (iOS 6), unguarded.
Bamboo_CFLAGS = -fobjc-arc -Wno-error=unguarded-availability -Wno-unguarded-availability

include $(THEOS_MAKE_PATH)/application.mk
