PLUGINS := /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
PKG := Packages/BlobMusicKit

# Uso: make cli ARGS="demo"   ·   make cli ARGS="install http://127.0.0.1:8787/manifest.json"
ARGS ?=

.PHONY: test build cli app demo-plugin catalog-plugin indexer-plugin clean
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
	python3 tools/lastfm-plugin/server.py 8790
indexer-plugin:
	python3 tools/indexer-plugin/server.py 8791
soulseek-plugin:
	python3 tools/soulseek-plugin/server.py 8792
lyrics-plugin:
	python3 tools/lyrics-plugin/server.py 8793

clean:
	rm -rf $(PKG)/.build
