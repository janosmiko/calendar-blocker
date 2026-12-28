.DEFAULT_GOAL := help
.PHONY: help build test screenshots app icon install reinstall cert

NAME := Calendar Blocker.app
APP := $(HOME)/Applications/$(NAME)
BUNDLE := .build/$(NAME)
export CALENDARBLOCKER_SIGN_IDENTITY := $(or $(CALENDARBLOCKER_SIGN_IDENTITY),Calendar Blocker Dev)
IDENTITY := $(CALENDARBLOCKER_SIGN_IDENTITY)

help: ## Show this help
	@grep -E '^[a-z]+:.*## ' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-12s %s\n", $$1, $$2}'

build: ## Build the app
	swift build

test: ## Run the tests
	swift test

screenshots: ## Draw the README images in docs from invented events
	mkdir -p docs
	SCREENSHOTS=1 RENDER_DIR="$(CURDIR)/docs" swift test --filter drawsTheScreenshots

app: ## Build the unsigned app bundle in .build
	swift build -c release $(SWIFT_FLAGS)
	rm -rf "$(BUNDLE)"
	mkdir -p "$(BUNDLE)/Contents/MacOS" "$(BUNDLE)/Contents/Resources"
	cp "$$(swift build -c release $(SWIFT_FLAGS) --show-bin-path)/CalendarBlocker" "$(BUNDLE)/Contents/MacOS/CalendarBlocker"
	cp Support/Info.plist "$(BUNDLE)/Contents/Info.plist"
	cp Support/AppIcon.icns "$(BUNDLE)/Contents/Resources/AppIcon.icns"

icon: ## Draw Support/AppIcon.icns again from Support/icon.swift
	swiftc Support/icon.swift -o .build/icon
	.build/icon .build/AppIcon.iconset
	iconutil -c icns .build/AppIcon.iconset -o Support/AppIcon.icns

install: app ## Build, sign and install Calendar Blocker.app to ~/Applications
	@# Without a fixed identity, macOS asks for calendar access again after every build.
	@security find-identity -p codesigning | grep -qF '"$(IDENTITY)"' || { echo "Run make cert first"; exit 1; }
	codesign --force --sign "$(IDENTITY)" "$(BUNDLE)"
	mkdir -p "$(HOME)/Applications"
	rm -rf "$(APP)"
	cp -R "$(BUNDLE)" "$(APP)"

reinstall: install ## Install, quit the running app and start the new one
	-pkill -x CalendarBlocker
	@# open would bring the old instance to front if it still runs.
	@for i in $$(seq 50); do pgrep -x CalendarBlocker >/dev/null || break; sleep 0.1; done
	open "$(APP)"

cert: ## Create the "Calendar Blocker Dev" signing identity
	scripts/make-cert.sh
