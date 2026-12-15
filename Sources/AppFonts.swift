import AppKit
import CoreText
import SwiftUI

/// Registers bundled fonts once and exposes metadata read from the actual font
/// files. No PostScript name is inferred from a filename.
@MainActor
enum AppFonts {
    private static var didRegister = false
    private static var namesByFamilyAndStyle: [String: [String: String]] = [:]

    static func registerBundledFonts() {
        guard !didRegister else { return }
        didRegister = true

        guard let directory = Bundle.main.resourceURL?.appendingPathComponent("Fonts", isDirectory: true),
              FileManager.default.fileExists(atPath: directory.path),
              let files = try? FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
              ) else {
            return
        }

        for url in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let ext = url.pathExtension.lowercased()
            guard ext == "ttf" || ext == "otf" else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)

            guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor] else {
                continue
            }
            for descriptor in descriptors {
                guard let postScriptName = CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute) as? String,
                      let family = CTFontDescriptorCopyAttribute(descriptor, kCTFontFamilyNameAttribute) as? String else {
                    continue
                }
                let style = CTFontDescriptorCopyAttribute(descriptor, kCTFontStyleNameAttribute) as? String ?? "Regular"
                namesByFamilyAndStyle[family, default: [:]][style] = postScriptName
            }
        }
    }

    static func postScriptName(family: String, styles: [String]) -> String? {
        guard let familyStyles = namesByFamilyAndStyle[family] else { return nil }
        for style in styles {
            if let name = familyStyles[style], isAvailable(name) {
                return name
            }
        }
        return nil
    }

    static func isAvailable(_ postScriptName: String) -> Bool {
        NSFont(name: postScriptName, size: 12) != nil
    }
}

@MainActor
enum AppFont {
    // Exact values extracted through CoreText from Resources/Fonts/*.ttf.
    private static let ubuntuRegular = "Ubuntu-Regular"
    private static let ubuntuMedium = "Ubuntu-Medium"
    private static let ubuntuBold = "Ubuntu-Bold"
    private static let ubuntuLight = "Ubuntu-Light"

    static func ui(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        let styles: [String]
        let verifiedFallback: String

        if weight == .ultraLight || weight == .thin || weight == .light {
            styles = ["Light", "Regular"]
            verifiedFallback = ubuntuLight
        } else if weight == .medium || weight == .semibold {
            styles = ["Medium", "Regular"]
            verifiedFallback = ubuntuMedium
        } else if weight == .bold || weight == .heavy || weight == .black {
            styles = ["Bold", "Medium", "Regular"]
            verifiedFallback = ubuntuBold
        } else {
            styles = ["Regular"]
            verifiedFallback = ubuntuRegular
        }

        if let dynamicName = AppFonts.postScriptName(family: "Ubuntu", styles: styles),
           AppFonts.isAvailable(dynamicName) {
            return .custom(dynamicName, size: size)
        }
        if AppFonts.isAvailable(verifiedFallback) {
            return .custom(verifiedFallback, size: size)
        }
        return .system(size: size, weight: weight)
    }

    static func mono(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        let styles: [String]
        if weight == .medium || weight == .semibold {
            styles = ["Medium", "Regular"]
        } else if weight == .bold || weight == .heavy || weight == .black {
            styles = ["Bold", "Medium", "Regular"]
        } else if weight == .ultraLight || weight == .thin || weight == .light {
            styles = ["Light", "Regular"]
        } else {
            styles = ["Regular"]
        }

        // Ubuntu Mono is not present in the current bundle. If added later,
        // its exact PostScript names are discovered from CoreText metadata.
        if let name = AppFonts.postScriptName(family: "Ubuntu Mono", styles: styles) {
            return .custom(name, size: size)
        }
        return .system(size: size, weight: weight, design: .monospaced)
    }
}
