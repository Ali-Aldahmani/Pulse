.PHONY: build run test dmg benchmark clean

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

clean:
	rm -rf build .build
