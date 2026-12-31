APP := build/Codex Speedline.app
CONTENTS := $(APP)/Contents
export TMPDIR := $(CURDIR)/.cache/tmp

.PHONY: build run dmg

build:
	mkdir -p ".cache/tmp" ".cache/modules" "$(CONTENTS)/MacOS" "$(CONTENTS)/Resources"
	swiftc -O $(SWIFTFLAGS) -module-cache-path "$(CURDIR)/.cache/modules" -framework AppKit Sources/*.swift -o "$(CONTENTS)/MacOS/CodexSpeedline"
	cp Info.plist "$(CONTENTS)/Info.plist"
	cp -R Resources/*.lproj "$(CONTENTS)/Resources/"
	cp Resources/Speedline.icns Collector/*.mjs ThirdParty/KDB-Wind-LICENSE "$(CONTENTS)/Resources/"
ifdef NODE_ROOT
	cp "$(NODE_ROOT)/bin/node" "$(CONTENTS)/MacOS/node"
	cp "$(NODE_ROOT)/LICENSE" "$(CONTENTS)/Resources/Node-LICENSE"
	plutil -replace LSMinimumSystemVersion -string 14.0 "$(CONTENTS)/Info.plist" 2>/dev/null || \
	plutil -insert LSMinimumSystemVersion -string 14.0 "$(CONTENTS)/Info.plist"
endif
	codesign --force --sign - "$(APP)"
	codesign --verify --deep --strict "$(APP)"

dmg:
	bash scripts/package.sh

run: build
	open "$(APP)"
