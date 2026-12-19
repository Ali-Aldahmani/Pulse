.PHONY: build run test dmg benchmark icon clean

build:
	Scripts/bundle.sh

run: build
	-pkill -x Pulse
	open build/Pulse.app

test:
	swift test

dmg: build
	Scripts/make-dmg.sh

benchmark:
	swift build -c release --arch arm64
	$$(swift build -c release --arch arm64 --show-bin-path)/Pulse --benchmark 30

icon:
	swift Scripts/make-icon.swift Support/AppIcon.icns

clean:
	rm -rf build .build
