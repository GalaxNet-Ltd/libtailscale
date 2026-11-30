# Copyright (c) Tailscale Inc & AUTHORS
# SPDX-License-Identifier: BSD-3-Clause

## Prettifies xcode output for xcode tests using xcpretty, if it is installed
XCPRETTIFIER := xcpretty
ifeq (, $(shell which $(XCPRETTIFIER)))
        XCPRETTIFIER := cat
endif

# Fail the make target when xcodebuild fails upstream of the formatter.
SHELL := /bin/bash

IOS_DEPLOYMENT_TARGET := 16.0

# The xcodebuild schemes will run the Makefile in the root directory to build
# the libtailscale.a and libtailscale_ios.a dependencies.

.PHONY: all
all: test ios macos ios-fat  ## Runs the tests and builds all library targets

# create a unversal framework contain macos+ios+ios-sim(for test in iphone simulator)
xcframework: macos ios ios-sim  ## Builds universal TailscaleKit.xcframework
	@echo
	@echo "::: Building TailscaleKit.xcframework for all platforms :::"
	cd .. && make clean
	mkdir -p ./build/Build/Products/Release-xcframework
	rm -rf ./build/Build/Products/Release-xcframework
	xcodebuild -create-xcframework \
		-framework ./build/Build/Products/Release/TailscaleKit.framework \
		-framework ./build/Build/Products/Release-iphoneos/TailscaleKit.framework \
		-framework ./build/Build/Products/Release-iphonesimulator/TailscaleKit.framework \
		-output ./build/Build/Products/Release-xcframework/TailscaleKit.xcframework

# we add MACH_O_TYPE=statclib for macOS to get rid of the complexity of dylib need signing.
.PHONY: macos
macos:  ## Builds TailscaleKit for macos to swift/build/Build/Products/Release (unsigned)
	@echo
	@echo "::: Building TailscaleKit.framework for macOS :::"
	cd .. && make c-archive
	mkdir -p build
	set -o pipefail; xcodebuild build -scheme "TailscaleKit (macOS)" \
	 -derivedDataPath build \
	 -configuration Release \
	 -destination 'platform=macOS,arch=arm64' \
	 CODE_SIGNING_ALLOWED=NO MACH_O_TYPE=staticlib | $(XCPRETTIFIER)

.PHONY: ios
ios:  ## Builds TailscaleKit for iOS to swift/build/Build/Products/Release-iphoneos (unsigned)
	@echo
	@echo "::: Building TailscaleKit.framework for iOS :::"
	cd .. && IPHONEOS_DEPLOYMENT_TARGET=$(IOS_DEPLOYMENT_TARGET) $(MAKE) c-archive-ios
	mkdir -p build
	set -o pipefail; xcodebuild build -scheme "TailscaleKit (iOS)" \
	 -derivedDataPath build \
	 -configuration Release \
	 -destination 'generic/platform=iOS' \
	 IPHONEOS_DEPLOYMENT_TARGET=$(IOS_DEPLOYMENT_TARGET) \
	 CODE_SIGNING_ALLOWED=NO | $(XCPRETTIFIER)

.PHONY: ios-sim
ios-sim:  ## Builds TailscaleKit for iOS to swift/build/Build/Products/Release-iphonesimulator (unsigned)
	@echo
	@echo "::: Building TailscaleKit.framework for iOS Simulator :::"
	cd .. && IPHONEOS_DEPLOYMENT_TARGET=$(IOS_DEPLOYMENT_TARGET) $(MAKE) c-archive-ios-sim
	mkdir -p build
	set -o pipefail; xcodebuild build -scheme "TailscaleKit (Simulator)" \
	 -derivedDataPath build \
	 -configuration Release \
	 -destination 'generic/platform=iOS Simulator' \
	 IPHONEOS_DEPLOYMENT_TARGET=$(IOS_DEPLOYMENT_TARGET) \
	 CODE_SIGNING_ALLOWED=NO | $(XCPRETTIFIER)

.PHONY: ios-fat
ios-fat: ios-sim ios ## Builds TailscaleKit.xcframework to swift/build/Build/Products/Release-iphonefat
	@echo 
	@echo "::: Building TailscaleKit.xcframework for ios and ios-simulator :::"
	mkdir -p ./build/Build/Products/Release-iphonefat
	xcodebuild -create-xcframework \
		-framework ./build/Build/Products/Release-iphoneos/TailscaleKit.framework \
		-framework ./build/Build/Products/Release-iphonesimulator/TailscaleKit.framework \
		-output ./build/Build/Products/Release-iphonefat/TailscaleKit.xcframework

.PHONY: test
test: ## Run tests (macOS)
	@echo 
	@echo "::: Running tests for TailscaleKit :::"
	cd ../tstestcontrol && make all
	cd .. && make c-archive
	mkdir -p build
	xcodebuild build-for-testing -scheme TailscaleKitXCTests \
	 -derivedDataPath build \
	 -configuration Debug \
	 -quiet \
	 -destination 'platform=macOS,arch=arm64' \
	 CODE_SIGNING_ALLOWED=NO
	xcodebuild test-without-building  -scheme TailscaleKitXCTests \
	 -derivedDataPath build \
	 -configuration Debug \
	 -destination 'platform=macOS,arch=arm64' \
	 CODE_SIGNING_ALLOWED=NO

.PHONY: clean
clean: ## Clean up build artifacts (including the libtailscale dependencies)
	cd .. && make clean
	rm -rf build 

.PHONY: help
help: ## Show this help
	@echo "\nSpecify a command. The choices are:\n"
	@grep -hE '^[0-9a-zA-Z_-]+:.*?## .*$$' ${MAKEFILE_LIST} | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[0;36m%-12s\033[m %s\n", $$1, $$2}'
	@echo ""

.DEFAULT_GOAL := help
