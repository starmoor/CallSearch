THEOS_PACKAGE_SCHEME ?= roothide
TARGET := iphone:clang:16.5:15.0

ifeq ($(THEOS_PACKAGE_SCHEME),rootless)
ARCHS = arm64
else
ARCHS = arm64e
endif

include $(THEOS)/makefiles/common.mk

TOOL_NAME = callsearch-cli

callsearch-cli_FILES = \
	main.m \
	../Core/NXCallCoreUtils.m \
	../Core/NXCallRecord.m \
	../Core/NXCallHistoryEngine.m \
	../Core/NXCallHistoryEngine+Storage.m \
	../Core/NXCallHistoryEngine+Deletion.m

callsearch-cli_CFLAGS = -fobjc-arc -Wall -I../Core
callsearch-cli_FRAMEWORKS = Foundation Contacts
callsearch-cli_LIBRARIES = sqlite3
callsearch-cli_INSTALL_PATH = /usr/local/bin

include $(THEOS_MAKE_PATH)/tool.mk
