# Panels — the native iOS 9 app.
#
#   make package        # build Panels.app and com.panels.readerapp_*_iphoneos-arm.deb
#   make package FINALPACKAGE=1
#
# Requires theos and an iOS SDK of 9.x or newer (theos/sdks has iPhoneOS9.3.sdk).
# Nothing here runs under a normal `xcodebuild`: there is no .xcodeproj, on purpose.
# The app is armv7 for the iPad 2, built with clang directly, so Xcode's own
# "no 32-bit" rule does not apply.

TARGET := iphone:clang:9.3:9.0
# The iPad 2 is armv7 (A5). armv7s buys nothing on this device and the 9.3 SDK's
# stubs have no armv7s slice of every system library, so armv7 is the whole list.
ARCHS := armv7

# Thumb code makes the armv7 linker fail to build a branch stub for imported
# Objective-C symbols ("armv7 has no pc-rel bx thumb instruction"); ARM code
# links cleanly and an iPad 2 does not notice the size difference.

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME := Panels

Panels_FILES := $(wildcard Panels/*.m)
Panels_FRAMEWORKS := Foundation UIKit CoreGraphics QuartzCore ImageIO QuickLook
Panels_LIBRARIES := z
Panels_CFLAGS := -fobjc-arc -Wno-deprecated-declarations -marm
# Linux is case sensitive: the file is entitlements.plist.
Panels_CODESIGN_FLAGS := -Sentitlements.plist
Panels_INSTALL_PATH := /Applications
# theos resolves resource paths from the project directory (ios/) and rsync keeps
# the basename, so these land at Panels.app/Icon.png and Icon@2x.png. Info.plist
# only gets into the bundle this way: theos copies the file list, not Panels/.
Panels_RESOURCE_FILES = $(THEOS_PROJECT_DIR)/Panels/Icon.png $(THEOS_PROJECT_DIR)/Panels/Icon@2x.png $(THEOS_PROJECT_DIR)/Panels/Info.plist

include $(THEOS_MAKE_PATH)/application.mk

# The web client is the same files the browser version ships; embed_web.py turns
# them into one .m file so the bundle layout never has to be guessed.
#
# Panels_FILES is a wildcard, so it only sees WebAssets.m when the file is there
# before make starts reading this file. Run the generator first (`make` on a
# clean tree), as the CI workflow does; this hook is the second chance.
before-all::
	@echo "==> embedding the web client"
	@python3 tools/embed_web.py ../web/public Panels/WebAssets.m
# git can hold the maintainer script without its executable bit (a tree written
# through the GitHub API does, because that API cannot set file modes), and
# dpkg-deb refuses a postinst that is not executable. This has to happen before
# theos stages layout/, hence before-all rather than before-package.
	@chmod 0755 layout/DEBIAN/postinst

after-clean::
	@rm -f Panels/WebAssets.m

# `make package` should leave an .ipa next to the .deb, for the sideload path.
after-package::
	@echo "==> packaging an IPA"
	@rm -rf .theos/ipa && mkdir -p .theos/ipa/Payload
	@cp -R .theos/_/Applications/Panels.app .theos/ipa/Payload/
	@cd .theos/ipa && zip -qry ../Panels.ipa Payload
	@cp .theos/Panels.ipa ../Panels.ipa
	@echo "    Panels.ipa"
