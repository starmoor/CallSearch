THEOS_PACKAGE_SCHEME ?= roothide
TARGET := iphone:clang:16.5:15.0

ifeq ($(THEOS_PACKAGE_SCHEME),rootless)
ARCHS = arm64
else
ARCHS = arm64e
endif

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = nxcallsearch nxcallkeep

nxcallsearch_FILES = Tweak.x T9Hook.x NXCallRecord.m NXCallHistoryEngine.m NXCallActionPresenter.m NXCallSearchResultsViewController.m NXCallPeerHistoryViewController.m NXInlineHistoryCardView.m NXT9SearchEngine.m NXT9OverlayView.m
nxcallsearch_CFLAGS = -fobjc-arc -Wall
nxcallsearch_FRAMEWORKS = UIKit Foundation Contacts ContactsUI
nxcallsearch_LIBRARIES = sqlite3

nxcallkeep_FILES = CallKeep.x
nxcallkeep_CFLAGS = -fobjc-arc -Wall
nxcallkeep_FRAMEWORKS = Foundation

include $(THEOS_MAKE_PATH)/tweak.mk
