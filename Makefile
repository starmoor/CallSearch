THEOS_PACKAGE_SCHEME ?= roothide
TARGET := iphone:clang:16.5:15.0

ifeq ($(THEOS_PACKAGE_SCHEME),rootless)
ARCHS = arm64
else
ARCHS = arm64e
endif

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = nxcallsearch nxcallkeep

nxcallsearch_FILES = \
	src/Hooks/Tweak.x \
	src/Hooks/T9Hook.x \
	src/Core/NXCallCoreUtils.m \
	src/Core/NXCallRecord.m \
	src/Core/NXCallUtils.m \
	src/Core/NXCallDiag.m \
	src/Core/NXCallHistoryEngine.m \
	src/Core/NXCallHistoryEngine+Storage.m \
	src/Core/NXCallHistoryEngine+Deletion.m \
	src/Search/NXCallSearchHeaderView.m \
	src/Search/NXCallResultCell.m \
	src/Search/NXDateRangePickerViewController.m \
	src/Search/NXCallSearchResultsViewController.m \
	src/Detail/NXInlineHistoryCardView.m \
	src/Detail/NXContactCallHeaderViewController.m \
	src/Detail/NXCallActionPresenter.m \
	src/Detail/NXRecentsHookCoordinator.m \
	src/MultiSelect/NXRecentsMultiSelectController.m \
	src/T9/NXT9SearchEngine.m \
	src/T9/NXT9OverlayView.m \
	src/T9/NXT9DialerCoordinator.m

nxcallsearch_CFLAGS = -fobjc-arc -Wall -Isrc -Isrc/Core -Isrc/Search -Isrc/Detail -Isrc/MultiSelect -Isrc/T9
nxcallsearch_FRAMEWORKS = UIKit Foundation Contacts ContactsUI
nxcallsearch_LIBRARIES = sqlite3

nxcallkeep_FILES = src/Hooks/CallKeep.x
nxcallkeep_CFLAGS = -fobjc-arc -Wall
nxcallkeep_FRAMEWORKS = Foundation

SUBPROJECTS += src/CLI

include $(THEOS_MAKE_PATH)/tweak.mk
include $(THEOS_MAKE_PATH)/aggregate.mk

before-package::
	@if [ "$(THEOS_PACKAGE_SCHEME)" = "rootless" ]; then \
		sed -e 's/^Package: com\.starmoor\.callsearch\.roothide$$/Package: com.starmoor.callsearch.rootless/' \
		    -e 's/^Name: CallSearch (roothide)$$/Name: CallSearch (rootless)/' \
		    "$(THEOS_STAGING_DIR)/DEBIAN/control" > "$(THEOS_STAGING_DIR)/DEBIAN/control.tmp" \
		  && mv "$(THEOS_STAGING_DIR)/DEBIAN/control.tmp" "$(THEOS_STAGING_DIR)/DEBIAN/control"; \
	fi

.PHONY: test
test:
	@zsh tests/run_tests.sh
