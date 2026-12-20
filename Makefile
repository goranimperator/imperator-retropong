APP_NAME    = Imperator RetroPong
BINARY_NAME = ImperatorRetroPong
BUNDLE      = build/$(APP_NAME).app
DIST        = dist
ZIP         = $(DIST)/Imperator-RetroPong-$(VERSION).zip

# AppKit picks the control generation from the sdk field of LC_BUILD_VERSION.
# SwiftPM stamps that field with the deployment target from Package.swift, not
# with the SDK it compiled against, so the stamp would stop following Xcode
# upgrades. Stamping the installed SDK here keeps it current; the minimum is
# macOS 27.3, as for every Imperator app. Verify with:
#   otool -l <binary> | grep -A4 LC_BUILD_VERSION
MIN_MACOS   = 27.3
SDK_VERSION = $(shell xcrun --sdk macosx --show-sdk-version)
SDK_STAMP   = -Xlinker -platform_version -Xlinker macos \
              -Xlinker $(MIN_MACOS) -Xlinker $(SDK_VERSION)

# Self-signed identity, not ad-hoc. The app registers a login item through
# SMAppService, and that registration is keyed to the bundle's designated
# requirement. Ad-hoc signing mints a new cdhash on every build, so every
# update would look like a different app and drop the login item. The
# Imperator Dev cert keeps the requirement stable across releases.
CODESIGN_IDENTITY ?= Imperator Dev

# The GitHub release notes. check-version, release and the build numbers come
# from imperator.mk, the release part every Imperator app shares (brandbook).
RELEASE_NOTES = Pong in the macOS menu bar, with CRT scanlines, five colour skins and Atari-style square-wave sound. The menu bar panel now behaves like the one in every other Imperator app: it opens and closes with no animation, closes when another app comes to the front, and a click on the menu bar icon opens or closes it. The copyright line in the About panel is easier to read. The app checks GitHub once a day for a newer release and shows it in the panel; updating is still by hand. Requires macOS 27.3. Signed with a self-signed certificate and not notarized, so Gatekeeper blocks the first launch, and the first launch of every downloaded update: click Done on the warning, then run \`xattr -dr com.apple.quarantine \"/Applications/$(APP_NAME).app\"\`.

.PHONY: all build clean run install dist readme-screenshot

all: build

build:
	swift build -c release $(SDK_STAMP)
	@rm -rf "$(BUNDLE)"
	@mkdir -p "$(BUNDLE)/Contents/MacOS" "$(BUNDLE)/Contents/Resources"
	cp ".build/release/$(BINARY_NAME)" "$(BUNDLE)/Contents/MacOS/$(BINARY_NAME)"
	cp Resources/Info.plist "$(BUNDLE)/Contents/Info.plist"
	cp Resources/AppIcon.icns "$(BUNDLE)/Contents/Resources/AppIcon.icns"
	codesign --force --sign "$(CODESIGN_IDENTITY)" "$(BUNDLE)"
	@echo "Built: $(BUNDLE)"

install: build
	@pkill -f $(BINARY_NAME) 2>/dev/null || true
	@sleep 0.5
	rm -rf "/Applications/$(APP_NAME).app"
	cp -R "$(BUNDLE)" "/Applications/$(APP_NAME).app"
	@echo "Installed: /Applications/$(APP_NAME).app"
	open "/Applications/$(APP_NAME).app"

run: build
	open "$(BUNDLE)"

# Replace the README screenshot with the real panel, captured from its own window
# (material and corners included, not a render). Nothing is saved. The terminal
# that runs it needs Screen Recording, because screencapture -l does the capture.
readme-screenshot: build
	@"$(BUNDLE)/Contents/MacOS/$(BINARY_NAME)" --readme-screenshot > build/readme-shot.log & \
	pid=$$!; \
	for i in 1 2 3 4 5 6 7 8 9 10; do sleep 0.5; grep -q panel-window build/readme-shot.log && break; done; \
	win=$$(sed -n 's/^panel-window //p' build/readme-shot.log); \
	if [ -z "$$win" ]; then kill $$pid; echo "no panel window reported"; exit 1; fi; \
	screencapture -x -o -l $$win Resources/Screenshot.png; \
	kill $$pid; \
	echo "Saved: Resources/Screenshot.png (window $$win)"

clean:
	rm -rf build dist

# Build a distributable zip. Safe -- touches nothing in git, nothing on the remote.
dist: check-version build
	@mkdir -p $(DIST)
	rm -f "$(ZIP)"
	# Stamp the version into the BUILT bundle, not the source, so a test zip
	# reports the version it will ship as without dirtying the working tree.
	# Editing Info.plist breaks the signature, so re-sign after.
	/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $(VERSION)" "$(BUNDLE)/Contents/Info.plist"
	/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(BUILD_NUMBER)" "$(BUNDLE)/Contents/Info.plist"
	codesign --force --sign "$(CODESIGN_IDENTITY)" "$(BUNDLE)"
	ditto -c -k --sequesterRsrc --keepParent "$(BUNDLE)" "$(ZIP)"
	@echo "Packaged: $(ZIP)"

include imperator.mk
