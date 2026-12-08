export DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer

APP := build/Build/Products/Debug/Arrange It All.app

.PHONY: project test build run

project:
	xcodegen generate

test:
	cd Packages/ArrangeCore && swift test

build: project
	xcodebuild -project ArrangeItAll.xcodeproj -scheme ArrangeItAll -configuration Debug -derivedDataPath build -allowProvisioningUpdates -quiet build

run: build
	pkill -x "Arrange It All" || true
	open "$(APP)"
