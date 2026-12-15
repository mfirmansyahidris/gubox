.PHONY: build app run test clean

build:
	swift build

app:
	Scripts/bundle-app.sh

run: app
	open build/Lookout.app

test:
	swift test

clean:
	rm -rf .build build
