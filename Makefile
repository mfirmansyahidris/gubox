.PHONY: build app run install test clean

build:
	swift build

app:
	Scripts/bundle-app.sh

run: app
	open build/guBOX.app

# Copies the apps into /Applications. Features that need a permission (Scroll) must
# run from there: macOS does not keep the permission for apps run from build/.
install: app
	-pkill -x GuBox; pkill -x GuBoxBar; pkill -x GuBoxScroll; pkill -x GuBoxNotch; pkill -x GuBoxVoice; pkill -x GuBoxAndroid
	for app in build/*.app; do ditto "$$app" "/Applications/$$(basename "$$app")"; done
	open /Applications/guBOX.app

test:
	swift test

clean:
	rm -rf .build build
