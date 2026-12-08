import AppKit
import XCTest

@testable import Mnevo

final class AppearanceTests: AppKitTestCase {
    func testColorsAndNativeSurfacePolicy() throws {
        var failures: [String] = []
        func check(_ condition: @autoclosure () -> Bool, _ message: String) {
            if !condition() { failures.append(message) }
        }
        check(NSColor.mnevoHex("#ff0080").mnevoHexString == "#FF0080", "RGB hex should round-trip")
        check(
            NSColor.mnevoHex("not a color").mnevoHexString == "#292929",
            "invalid RGB should use the safe default")
        check(
            NSColor.white.mnevoContrastingText.mnevoHexString == "#000000",
            "light accents need dark text")
        check(
            NSColor.black.mnevoContrastingText.mnevoHexString == "#FFFFFF",
            "dark accents need light text")
        check(
            NSColor.systemYellow.mnevoContrastingText.mnevoHexString == "#000000",
            "bright chromatic accents need dark text")
        var settings = AppSettings()
        check(settings.nsAppearance?.name == .darkAqua, "dark theme must reach AppKit")
        settings.theme = .light
        check(settings.nsAppearance?.name == .aqua, "light theme must reach AppKit")
        settings.theme = .system
        check(settings.nsAppearance == nil, "system theme must inherit native appearance")
        settings.accentHex = "#FF0080"
        check(
            settings.accentColor.mnevoHexString == "#FF0080",
            "selection should use configured accent")
        check(
            resolvedSurface(.liquidGlass, reduceTransparency: true) == .solid,
            "Reduce Transparency must disable glass")
        check(
            resolvedSurface(.frosted, reduceTransparency: true) == .solid,
            "Reduce Transparency must disable blur")

        settings.useCustomBackground = true
        settings.surface = .solid
        settings.theme = .dark
        settings.backgroundHex = "#FFFFFF"
        settings.nsAppearance?.performAsCurrentDrawingAppearance {
            check(
                settings.bodyColor.mnevoHexString == "#000000",
                "white solid background must use dark body text even in dark theme")
            check(
                settings.secondaryTextColor.mnevoHexString == "#000000",
                "white solid background must retain readable secondary text")
        }
        settings.theme = .light
        settings.backgroundHex = "#000000"
        settings.nsAppearance?.performAsCurrentDrawingAppearance {
            check(
                settings.bodyColor.mnevoHexString == "#FFFFFF",
                "black solid background must use light body text even in light theme")
            check(
                settings.secondaryTextColor.mnevoHexString == "#FFFFFF",
                "black solid background must retain readable secondary text")
        }
        settings.surface = .liquidGlass
        check(
            customSolidInk(settings, reduceTransparency: true)?.mnevoHexString == "#FFFFFF",
            "reduced-transparency fallback must adapt ink to custom background")
        settings.surface = .frosted
        check(
            customSolidInk(settings, reduceTransparency: false) == nil,
            "normal material surfaces should retain semantic text colors")
        settings.useCustomBackground = false
        check(
            customSolidInk(settings, reduceTransparency: true) == nil,
            "native solid backgrounds should retain semantic text colors")
        settings = AppSettings()

        let surface = AppearanceSurface(frame: NSRect(x: 0, y: 0, width: 320, height: 240))
        let label = NSTextField(labelWithString: "Readable content")
        surface.content.addSubview(label)
        settings.opacity = 0.65
        for style in SurfaceStyle.allCases {
            settings.surface = style
            for _ in 0..<3 { surface.apply(settings) }
            surface.layoutSubtreeIfNeeded()
            check(
                surface.subviews.count == 2,
                "appearance changes must keep only one backdrop and content host")
            check(
                surface.content.superview === surface,
                "content must stay above, outside the translucent backdrop")
            check(
                label.superview === surface.content,
                "switching material must retain existing controls")
            check(
                surface.content.alphaValue == 1 && surface.alphaValue == 1,
                "transparency must not fade content")
            check(
                surface.content.frame.size == surface.bounds.size, "content must fill the surface")
        }
        surface.setFrameSize(NSSize(width: 480, height: 360))
        surface.layoutSubtreeIfNeeded()
        check(surface.content.frame.size == surface.bounds.size, "content must follow resize")
        let parent = NSView(frame: surface.frame)
        parent.appearance = NSAppearance(named: .darkAqua)
        parent.addSubview(surface)
        settings.theme = .system
        settings.surface = .solid
        settings.useCustomBackground = false
        surface.apply(settings)
        let darkBackground = surface.subviews.first?.layer?.backgroundColor
        parent.appearance = NSAppearance(named: .aqua)
        surface.viewDidChangeEffectiveAppearance()
        check(
            surface.subviews.first?.layer?.backgroundColor != darkBackground,
            "system theme must update a solid backdrop when inherited appearance changes")
        if !failures.isEmpty {
            throw NSError(
                domain: "Mnevo.AppearanceTests", code: 1,
                userInfo: [NSLocalizedDescriptionKey: failures.joined(separator: "; ")])
        }
    }
}
