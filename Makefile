PLUGINS := /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
PKG := Packages/BlobMusicKit

# Uso: make cli ARGS="demo"   ·   make cli ARGS="install http://127.0.0.1:8787/manifest.json"
ARGS ?=

.PHONY: test build cli app demo-plugin archive-plugin torrent-plugin clean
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
archive-plugin:
	python3 tools/archive-plugin/server.py 8789
torrent-plugin:
	python3 tools/torrent-plugin/server.py 8788
clean:
	rm -rf $(PKG)/.build
