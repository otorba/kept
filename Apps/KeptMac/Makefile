contents = .build/Kept.app/Contents
ui = ../../Packages/KeptUI/Sources/KeptUI

.PHONY: app iphone-icon
app: .build/Kept.icns
	swift build -c release --product Kept
	mkdir -p $(contents)/MacOS $(contents)/Resources
	cp .build/release/Kept $(contents)/MacOS/
	cp Bundle/Info.plist $(contents)/
	cp .build/Kept.icns $(contents)/Resources/
	codesign --force --sign - .build/Kept.app
	codesign --verify --strict .build/Kept.app

.build/RenderIcon: Bundle/Icon.swift $(ui)/KeptMark.swift $(ui)/Palette.swift
	mkdir -p .build
	swiftc -parse-as-library $^ -o .build/RenderIcon

iphone-icon: .build/RenderIcon
	.build/RenderIcon ../KeptiOS/Kept/Assets.xcassets/AppIcon.appiconset/AppIcon.png

.build/Kept.icns: .build/RenderIcon
	mkdir -p .build/Kept.iconset
	.build/RenderIcon
	iconutil --convert icns .build/Kept.iconset
