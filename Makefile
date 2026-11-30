PLUGINS := /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
PKG := Packages/BlobMusicKit

# `make cli -- <carpeta>` pasa la carpeta como argumento posicional al CLI.
ARGS := $(filter-out test build cli app clean,$(MAKECMDGOALS))

.PHONY: test build cli app clean $(ARGS)
test:
	swift test --package-path $(PKG) -Xswiftc -plugin-path -Xswiftc $(PLUGINS)
build:
	swift build --package-path $(PKG)
cli:
	swift run --package-path $(PKG) blobmusic-cli $(ARGS)
# Las metas posicionales de `make cli -- <carpeta>` no hacen nada por sí solas.
ifneq ($(ARGS),)
$(ARGS): ; @true
endif
app:
	swift run --package-path $(PKG) BlobMusic
clean:
	rm -rf $(PKG)/.build
