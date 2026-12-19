contents = .build/Kept.app/Contents
ui = ../../Packages/KeptUI/Sources/KeptUI

.PHONY: app
app: .build/Kept.icns
	swift build -c release --product Kept
	mkdir -p $(contents)/MacOS $(contents)/Resources
	cp .build/release/Kept $(contents)/MacOS/
	cp Bundle/Info.plist $(contents)/
	cp .build/Kept.icns $(contents)/Resources/
	codesign --force --sign - .build/Kept.app
	codesign --verify --strict .build/Kept.app

.build/Kept.icns: Bundle/Icon.swift $(ui)/KeptMark.swift $(ui)/Palette.swift
	mkdir -p .build/Kept.iconset
	swiftc -parse-as-library $^ -o .build/RenderIcon
	.build/RenderIcon
	iconutil --convert icns .build/Kept.iconset
