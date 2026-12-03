.PHONY: build test clean

build:
	@sh scripts/build-dmg.sh

test:
	swift test

clean:
	rm -rf build .build
