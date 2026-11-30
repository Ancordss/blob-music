PLUGINS := /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
PKG := Packages/BlobMusicKit

.PHONY: test build cli app clean
test:
	swift test --package-path $(PKG) -Xswiftc -plugin-path -Xswiftc $(PLUGINS)
build:
	swift build --package-path $(PKG)
cli:
	swift run --package-path $(PKG) blobmusic-cli
app:
	swift run --package-path $(PKG) BlobMusic
clean:
	rm -rf $(PKG)/.build
