SHELL := /bin/bash
PROJECT      := VeyaMoney.xcodeproj
SCHEME       := VeyaMoney
BUNDLE_ID    := in.veyastudio.veyamoney
DEVICE       ?= iPhone 18 Pro
CONFIGURATION ?= Debug
DERIVED_DATA := .build

APP          := $(DERIVED_DATA)/Build/Products/$(CONFIGURATION)-iphonesimulator/$(SCHEME).app

SIMCTL       := xcrun simctl
# Target the simulator by UDID, not name: two simulators can share a name, and
# simctl then boots one and launches on the other.
SIM_ID       := $(shell ./scripts/sim-id.sh "$(DEVICE)")
# Extra arguments for the app at launch, e.g. -signInToDemo -skipLock (`make dev`).
LAUNCH_ARGS  ?=
# FRESH=1 removes the app (and its settings) before installing, like a first download (`make prod`).
FRESH        ?=
XCODEBUILD   := xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration $(CONFIGURATION) -derivedDataPath $(DERIVED_DATA)

.PHONY: generate build test-app ipa upload sign run boot install launch watch clean simulators phone devices

# Regenerate VeyaMoney.xcodeproj from project.yml.
# One at a time: two runs at once (make watch plus a make build elsewhere) both write
# VeyaMoney.xcodeproj and the second fails with "File exists". A lock older than a minute is left
# over from a killed run and is taken over.
generate:
	@mkdir -p $(DERIVED_DATA); lock=$(DERIVED_DATA)/xcodegen.lock; \
	until mkdir $$lock 2>/dev/null; do \
	  [ -n "$$(find $$lock -maxdepth 0 -mmin +1 2>/dev/null)" ] && rmdir $$lock; sleep 0.2; \
	done; \
	trap 'rmdir $$lock 2>/dev/null' EXIT INT TERM; \
	xcodegen generate

## One xcodebuild at a time: two at once share .build and fail with "database is locked". A lock older
## than 20 minutes is left over from a killed run and is taken over.
LOCKED = mkdir -p $(DERIVED_DATA); lock=$(DERIVED_DATA)/xcodebuild.lock; \
	until mkdir $$lock 2>/dev/null; do \
	  [ -n "$$(find $$lock -maxdepth 0 -mmin +20 2>/dev/null)" ] && rmdir $$lock; sleep 2; \
	done; \
	trap 'rmdir $$lock 2>/dev/null' EXIT INT TERM;

## Build the app for the simulator
build: generate
	@$(LOCKED) $(XCODEBUILD) -destination "platform=iOS Simulator,id=$(SIM_ID)" build
	@$(MAKE) --no-print-directory sign

## Run the unit tests (Tests/VeyaMoneyTests) on the simulator. ONLY=AlertParserTests runs one suite.
test-app: generate
	@$(LOCKED) $(XCODEBUILD) -destination "platform=iOS Simulator,id=$(SIM_ID)" \
	  $(if $(ONLY),-only-testing:VeyaMoneyTests/$(ONLY)) test 2>&1 | \
	  grep -E "error:|✘|✔ Test run|Test run with|passed after|failed after|\*\* TEST" ; exit $${PIPESTATUS[0]}

# Re-sign the bundle. Incremental builds can leave the app unsigned once a
# framework is embedded, and the simulator then refuses to launch it with
# "did not return a process handle nor launch error".
sign:
	@codesign --verify "$(APP)" 2>/dev/null || { \
		echo "[sign] bundle was unsigned — re-signing"; \
		find "$(APP)/Frameworks" -maxdepth 1 -name "*.framework" -exec \
			codesign --force --sign - --timestamp=none {} \; >/dev/null 2>&1 || true; \
		find "$(APP)/PlugIns" -maxdepth 1 -name "*.appex" -exec \
			codesign --force --sign - --timestamp=none --generate-entitlement-der {} \; >/dev/null 2>&1 || true; \
		codesign --force --sign - --timestamp=none --generate-entitlement-der "$(APP)" >/dev/null 2>&1; \
	}

# Boot the target simulator (no-op if already booted) and bring up DeviceHub (Xcode 27's simulator window).
# Without the window the app still launches, just headless where you can't see it.
boot:
	@$(SIMCTL) boot "$(SIM_ID)" 2>/dev/null || true
	@open -g "$$(xcode-select -p)/../Applications/DeviceHub.app"

# Install the built .app onto the booted simulator
install: boot
	@$(if $(FRESH),$(SIMCTL) uninstall "$(SIM_ID)" $(BUNDLE_ID) 2>/dev/null || true)
	$(SIMCTL) install "$(SIM_ID)" "$(APP)"

# Launch the app on the simulator, bringing it to the foreground
launch:
	@$(SIMCTL) terminate "$(SIM_ID)" $(BUNDLE_ID) 2>/dev/null || true
	$(SIMCTL) launch "$(SIM_ID)" $(BUNDLE_ID) $(LAUNCH_ARGS)

## Build, install, and boot the UI on the simulator
run: build install launch

## Rebuild and relaunch on every save
watch:
	@./scripts/watch.sh

# make phone: pin a phone with PHONE=<udid>; otherwise the first paired iPhone is used.
PHONE        ?=
# The phone can't reach the Mac's localhost: point it at the Mac on the LAN. Start the backend with
# S3_PUBLIC_ENDPOINT=http://<this IP>:9000 so receipt links work from the phone too.
LAN_IP       := $(shell ipconfig getifaddr en0 2>/dev/null)
PHONE_API_URL ?= http://$(LAN_IP):3000
PHONE_APP    := $(DERIVED_DATA)/Build/Products/$(CONFIGURATION)-iphoneos/$(SCHEME).app
# make ipa: where the archive goes, and the build number: one more than the last, kept in project.yml.
ARCHIVE      := $(DERIVED_DATA)/VeyaMoney.xcarchive
# Worked out once (:=), so writing it back to project.yml mid-recipe doesn't move it on again. Override with BUILD_NUMBER=….
ifndef BUILD_NUMBER
BUILD_NUMBER := $(shell echo $$(( $$(sed -n 's/^ *CURRENT_PROJECT_VERSION: "\([0-9]*\)"/\1/p' project.yml) + 1 )))
endif
DEVICES_JSON := $(DERIVED_DATA)/devices.json
# App Store Connect API key (make ipa, and make phone without an Apple ID in Xcode). Not secret: the .p8 file is.
#   Override with ASC_KEY_ID=… ASC_ISSUER=…
ASC_KEY_ID   ?= 4YV8AVCZ22
ASC_ISSUER   ?= e345d612-3f08-43c3-9aa8-221e8d979206
ASC_KEY_PATH ?= $(HOME)/.appstoreconnect/private_keys/AuthKey_$(ASC_KEY_ID).p8
ASC_AUTH     := $(if $(and $(ASC_KEY_ID),$(ASC_ISSUER)),-authenticationKeyPath $(ASC_KEY_PATH) -authenticationKeyID $(ASC_KEY_ID) -authenticationKeyIssuerID $(ASC_ISSUER))

## Archive a release build (live backend) into an App Store IPA in .build/export
ipa: generate
	@test -n "$(ASC_AUTH)" || { echo "Set ASC_KEY_ID and ASC_ISSUER (App Store Connect API key) first"; exit 1; }
	@rm -rf $(ARCHIVE)
	@$(LOCKED) xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Release -derivedDataPath $(DERIVED_DATA) \
	  -destination "generic/platform=iOS" -archivePath $(ARCHIVE) -allowProvisioningUpdates $(ASC_AUTH) \
	  CURRENT_PROJECT_VERSION=$(BUILD_NUMBER) archive | grep -E "error:|warning: .*sign|\*\* ARCHIVE" ; test $${PIPESTATUS[0]} -eq 0
	xcodebuild -exportArchive -archivePath $(ARCHIVE) -exportOptionsPlist scripts/ExportOptions.plist \
	  -exportPath $(DERIVED_DATA)/export -allowProvisioningUpdates $(ASC_AUTH) | grep -E "error|EXPORT" ; test $${PIPESTATUS[0]} -eq 0
	@sed -i '' 's/^\( *CURRENT_PROJECT_VERSION:\) "[0-9]*"/\1 "$(BUILD_NUMBER)"/' project.yml
	@echo "→ build $(BUILD_NUMBER): $(CURDIR)/$(DERIVED_DATA)/export/VeyaMoney.ipa (make upload sends it to TestFlight; commit project.yml)"

## Upload the IPA from make ipa to App Store Connect; it shows in TestFlight after Apple processes it
upload:
	@test -f $(DERIVED_DATA)/export/VeyaMoney.ipa || { echo "No IPA yet: run make ipa first"; exit 1; }
	@xcrun altool --upload-app -f $(DERIVED_DATA)/export/VeyaMoney.ipa -t ios --apiKey $(ASC_KEY_ID) --apiIssuer $(ASC_ISSUER) 2>&1 \
	  | grep -E "UPLOAD|ERROR: .*(rejected|already|Invalid|redundant)|Delivery UUID|error:" | grep -v CDUploaderStateInfoResumeFilePath; \
	  test $${PIPESTATUS[0]} -eq 0 && echo "→ processing takes about 10-20 minutes; TestFlight emails you when it's ready"

## Build, install, and open on a connected iPhone (USB or Wi-Fi), against the backend on this Mac
phone: generate
	@mkdir -p $(DERIVED_DATA)
	@xcrun devicectl list devices --json-output $(DEVICES_JSON) >/dev/null 2>&1 || true
	@dev="$(PHONE)"; \
	if [ -z "$$dev" ]; then \
	  dev=$$(python3 -c 'import json;\
d=json.load(open("$(DEVICES_JSON)"))["result"]["devices"];\
p=[x for x in d if x.get("hardwareProperties",{}).get("platform")=="iOS"\
  and x.get("hardwareProperties",{}).get("reality")=="physical"\
  and x.get("connectionProperties",{}).get("pairingState")=="paired"];\
print(p[0]["hardwareProperties"]["udid"] if p else "")' 2>/dev/null); \
	fi; \
	if [ -z "$$dev" ]; then \
	  echo "✗ no paired iPhone found (USB or same Wi-Fi). What devicectl sees:"; \
	  xcrun devicectl list devices; \
	  echo "  Unpaired? xcrun devicectl manage pair --device <udid>, then accept Trust and enter the passcode."; \
	  exit 1; \
	fi; \
	echo "→ building for iPhone $$dev (backend at $(PHONE_API_URL))"; \
	$(XCODEBUILD) -destination "id=$$dev" -allowProvisioningUpdates $(ASC_AUTH) VEYAMONEY_API_URL=$(PHONE_API_URL) build \
	  || { echo "✗ build or signing failed. \"No Accounts\" means Xcode has no Apple ID: Xcode > Settings > Accounts, add one on team NQ55M2U74M (or pass ASC_KEY_ID + ASC_ISSUER)."; exit 1; }; \
	locked=$$(xcrun devicectl device info lockState --device "$$dev" --json-output $(DERIVED_DATA)/lock.json >/dev/null 2>&1; \
	  python3 -c 'import json;r=json.load(open("$(DERIVED_DATA)/lock.json")).get("result",{});print("yes" if r.get("passcodeRequired") else "no")' 2>/dev/null); \
	if [ "$$locked" = "yes" ]; then \
	  echo "✗ the iPhone is locked. iOS won't launch apps on a locked phone. Unlock it and re-run (the build is cached)."; \
	  exit 1; \
	fi; \
	echo "→ installing"; \
	xcrun devicectl device install app --device "$$dev" "$(PHONE_APP)" >/dev/null || exit $$?; \
	xcrun devicectl device process launch --device "$$dev" --terminate-existing $(BUNDLE_ID) >/dev/null \
	  || { echo "✗ launch failed. First install from a new developer? On the phone: Settings > General > VPN & Device Management > trust the developer, and turn on Developer Mode."; exit 1; }; \
	echo "✓ running on the iPhone"

## List paired devices
devices:
	xcrun devicectl list devices

## List available iOS simulators
simulators:
	$(SIMCTL) list devices available | grep -i iphone

## Remove build artifacts and generated project
clean:
	rm -rf $(DERIVED_DATA) $(PROJECT)
