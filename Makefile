SHELL := /bin/bash
.DEFAULT_GOAL := check
HOST := build/macos_host
APP := output/MeterLab.app
LIB := libmeter_bridge.dylib
CARGO := cargo
FLUTTER := flutter --no-version-check
export FLUTTER_SUPPRESS_ANALYTICS := true
export DART_SUPPRESS_ANALYTICS := true
ifeq ($(wildcard .tools/cargo/bin/cargo),.tools/cargo/bin/cargo)
export CARGO_HOME := $(CURDIR)/.tools/cargo
export RUSTUP_HOME := $(CURDIR)/.tools/rustup
export PATH := $(CARGO_HOME)/bin:$(PATH)
CARGO := $(CARGO_HOME)/bin/cargo
endif

.PHONY: check rustcheck appcheck deps kernel host prototype package run example console source
check: rustcheck appcheck

rustcheck:
	"$(CARGO)" fmt --all --check
	"$(CARGO)" clippy --workspace --all-targets --locked -- -D warnings
	"$(CARGO)" build --workspace --all-targets --locked

deps:
	cd app && $(FLUTTER) pub get --enforce-lockfile $(PUB_FLAGS)

appcheck: deps
	cd app && dart format --output=none --set-exit-if-changed lib
	cd app && $(FLUTTER) analyze --no-pub

example:
	"$(CARGO)" run --locked -p meter-protocols --example read_meter

console:
	"$(CARGO)" run --quiet --locked -p meter-app --example console

source:
	python3 scripts/source_archive.py
	unzip -tq output/MeterLab-source.zip

kernel:
	"$(CARGO)" build --locked --release -p meter-bridge

host: deps
	test "$$(uname -s)" = Darwin && test "$$(uname -m)" = arm64
	@if [ ! -d "$(HOST)/macos/Runner.xcodeproj" ]; then \
		$(FLUTTER) create --no-pub --project-name meter_studio --org com.meterlab --platforms=macos $(HOST); \
	fi
	cp app/pubspec.yaml app/pubspec.lock $(HOST)/
	cp -R app/lib/. $(HOST)/lib/
	cp app/runner/MainFlutterWindow.swift app/runner/Release.entitlements $(HOST)/macos/Runner/
	cp app/runner/AppInfo.xcconfig $(HOST)/macos/Runner/Configs/
	xcrun swift app/runner/icon.swift $(HOST)/macos/Runner/Assets.xcassets/AppIcon.appiconset
	cd $(HOST) && $(FLUTTER) pub get --offline --enforce-lockfile
	cd $(HOST) && $(FLUTTER) build macos --release --no-pub

prototype: kernel host
	mkdir -p output
	ditto "$(HOST)/build/macos/Build/Products/Release/MeterLab.app" "$(APP)"
	cp "target/release/$(LIB)" "$(APP)/Contents/Frameworks/"
	codesign --force --sign - --timestamp=none "$(APP)/Contents/Frameworks/$(LIB)"
	codesign --force --sign - --timestamp=none --entitlements app/runner/Release.entitlements "$(APP)"
	codesign --verify --deep --strict --verbose=2 "$(APP)"

package: prototype
	ditto -c -k --keepParent "$(APP)" output/MeterLab-macOS-arm64.zip
	unzip -tq output/MeterLab-macOS-arm64.zip

run: prototype
	open "$(APP)"
