PLUGINS := /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
PKG := Packages/BlobMusicKit

# Uso: make cli ARGS="demo"   ·   make cli ARGS="install http://127.0.0.1:8787/manifest.json"
ARGS ?=

.PHONY: test build cli app bundle demo-plugin catalog-plugin indexer-plugin peer-plugin lyrics-plugin local-plugin clean
test:
	swift test --package-path $(PKG) -Xswiftc -plugin-path -Xswiftc $(PLUGINS)
build:
	swift build --package-path $(PKG)
cli:
	swift run --package-path $(PKG) blobmusic-cli $(ARGS)
app:
	swift run --package-path $(PKG) BlobMusic
demo-plugin:
	python3 tools/demo-plugin/server.py 8787
catalog-plugin:
	python3 tools/catalog-plugin/server.py 8790
indexer-plugin:
	python3 tools/indexer-plugin/server.py 8791
soulseek-plugin:
	python3 tools/peer-plugin/server.py 8792
lyrics-plugin:
	python3 tools/lyrics-plugin/server.py 8793
local-plugin:
	python3 tools/local-plugin/server.py 8794

# .app para macOS: binario release + Info.plist + icono + firma ad-hoc + zip.
VERSION ?= 1.0.0
BUILD ?= 1
APP := .build/BlobMusic.app
ZIP := .build/BlobMusic-$(VERSION)-macos.zip
DMG := .build/BlobMusic-$(VERSION)-macos.dmg

bundle:
	swift build --package-path $(PKG) -c release
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp $(PKG)/.build/release/BlobMusic $(APP)/Contents/MacOS/BlobMusic
	sed -e 's/__VERSION__/$(VERSION)/' -e 's/__BUILD__/$(BUILD)/' packaging/Info.plist > $(APP)/Contents/Info.plist
	swift tools/make-icon.swift /tmp/blobmusic-icon.png
	rm -rf /tmp/AppIcon.iconset && mkdir -p /tmp/AppIcon.iconset
	for s in 16 32 64 128 256 512; do \
	  sips -z $$s $$s /tmp/blobmusic-icon.png --out /tmp/AppIcon.iconset/icon_$${s}x$${s}.png >/dev/null; \
	  sips -z $$((s*2)) $$((s*2)) /tmp/blobmusic-icon.png --out /tmp/AppIcon.iconset/icon_$${s}x$${s}@2x.png >/dev/null; \
	done
	iconutil -c icns /tmp/AppIcon.iconset -o $(APP)/Contents/Resources/AppIcon.icns
	codesign --force --deep --sign - $(APP)
	rm -f $(ZIP)
	ditto -c -k --keepParent $(APP) $(ZIP)
	@echo "built $(APP) and $(ZIP)"

# DMG con la app y un enlace a /Applications para arrastrar e instalar.
dmg: bundle
	rm -rf .build/dmg-staging $(DMG)
	mkdir -p .build/dmg-staging
	cp -R $(APP) .build/dmg-staging/BlobMusic.app
	ln -s /Applications .build/dmg-staging/Applications
	hdiutil create -volname "BlobMusic $(VERSION)" -srcfolder .build/dmg-staging \
	  -ov -format UDZO $(DMG)
	rm -rf .build/dmg-staging
	@echo "built $(DMG)"

clean:
	rm -rf $(PKG)/.build
