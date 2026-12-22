.PHONY: build app run install test clean

build:
	swift build

app:
	Scripts/bundle-app.sh

run: app
	open build/Lookout.app

# Copies the apps into /Applications. Features that need a permission (Scroll) must
# run from there: macOS does not keep the permission for apps run from build/.
install: app
	-pkill -x Lookout; pkill -x LookoutBar; pkill -x LookoutScroll; pkill -x LookoutIsland
	for app in build/*.app; do ditto "$$app" "/Applications/$$(basename "$$app")"; done
	open /Applications/Lookout.app

test:
	swift test

clean:
	rm -rf .build build
