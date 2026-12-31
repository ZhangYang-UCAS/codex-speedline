APP := build/Codex Speedline.app
CONTENTS := $(APP)/Contents
export TMPDIR := $(CURDIR)/.cache/tmp

.PHONY: build run

build:
	mkdir -p ".cache/tmp" ".cache/modules" "$(CONTENTS)/MacOS" "$(CONTENTS)/Resources"
	swiftc -O -module-cache-path "$(CURDIR)/.cache/modules" -framework AppKit Sources/*.swift -o "$(CONTENTS)/MacOS/CodexSpeedline"
	cp Info.plist "$(CONTENTS)/Info.plist"
	cp -R Resources/*.lproj "$(CONTENTS)/Resources/"
	cp Collector/*.mjs ThirdParty/KDB-Wind-LICENSE "$(CONTENTS)/Resources/"
	codesign --force --sign - "$(APP)"
	codesign --verify --strict "$(APP)"

run: build
	open "$(APP)"
