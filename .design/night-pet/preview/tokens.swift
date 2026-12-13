import AppKit
import CoreText
import SwiftUI

enum PetTokens {
    static let primary = Color(nsColor: rgb(0xFFC48A))
    static let surface = Color(nsColor: rgb(0x231B3A))
    static let onSurface = Color(nsColor: rgb(0xF7EDE2))
    static let muted = Color(nsColor: rgb(0xC3B5DA))
    static let line = Color(nsColor: rgb(0x3B2F5C))

    static let title: CGFloat = 16
    static let body: CGFloat = 12
    static let small: CGFloat = 11
    static let input: CGFloat = 13

    static let space4: CGFloat = 4
    static let space6: CGFloat = 6
    static let space8: CGFloat = 8
    static let space10: CGFloat = 10
    static let space12: CGFloat = 12
    static let space14: CGFloat = 14
    static let space16: CGFloat = 16
    static let windowBorder: CGFloat = 3
    static let controlBorder: CGFloat = 2
    static let windowShadow: CGFloat = 8
    static let buttonShadow: CGFloat = 3
    static let windowWidth: CGFloat = 420
    static let swatch = CGSize(width: 40, height: 34)

    static func font(_ points: CGFloat) -> Font { .custom("Silkscreen", fixedSize: points) }

    static func registerFont() {
        guard let url = Bundle.main.url(forResource: "Silkscreen-Regular", withExtension: "ttf", subdirectory: "fonts") else {
            NSLog("Night Pet Preview: bundled Silkscreen font is missing")
            return
        }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }
}

// Drawing measurements from the picked boards, plus the sizes specified by the plan.
enum FirstLaunchGeometry {
    static let titleBar: CGFloat = 24
    static let titleDot: CGFloat = 11
    static let titleDotGap: CGFloat = 7
    static let buttonInset: CGFloat = 7
    static let dotGap: CGFloat = 5
    static let pickerHeight: CGFloat = 74
    static let roomHeight: CGFloat = 190
    static let floorHeight: CGFloat = 46
    static let menuHeight: CGFloat = 14
    static let menuStrokeHeight: CGFloat = 4
    static let menuDash: CGFloat = 10
    static let menuWideDash: CGFloat = 22
    static let moonWindow = CGSize(width: 84, height: 64)
    static let moonOrigin = CGPoint(x: 24, y: 26)
    static let moonOffset: CGFloat = 24
    static let moonPixel: CGFloat = 2
    static let starPoints: [(CGFloat, CGFloat)] = [(0.32, 0.79), (0.71, 0.20), (0.49, 0.81), (0.62, 0.84), (0.76, 0.12)]
    static let dockTile: CGFloat = 22
    static let dockOverlap: CGFloat = 4
    static let comparisonHeight: CGFloat = 84
    static let comparisonTile: CGFloat = 10
    static let comparisonMenuHeight: CGFloat = 12
    static let comparisonMenuDash: CGFloat = 9
    static let comparisonWideDash: CGFloat = 18
    static let comparisonCatBottom: CGFloat = 18
    static let cat = CGSize(width: 22, height: 19)
    static let icon = CGSize(width: 20, height: 17)
    static let comparisonScale: CGFloat = 2
    static let renderScale: CGFloat = 2
    static let hintWidth: CGFloat = 220
    static let puff: CGFloat = 5
    static let ring = CGSize(width: 44, height: 16)
}

enum MenuGeometry {
    static let width: CGFloat = 320
    static let blockGap = PetTokens.space14
    static let ring = PetTokens.windowBorder
    static let shadow = PetTokens.space6
    static let blockPadding = PetTokens.space10
    static let horizontalPadding = PetTokens.space12
    static let listPadding = PetTokens.space6
    static let rowHeight: CGFloat = 30
    static let iconGap = PetTokens.space10
    static let panelPadding = PetTokens.space8
    static let switchSize = CGSize(width: 28, height: 14)
    static let switchKnob = PetTokens.space6
    static let swatchColumns = 5
    static let swatchScale: CGFloat = 1
    static let listIconScale: CGFloat = 2
    static let moonScale: CGFloat = 3
    static let barIconHeight: CGFloat = 22
    static let anchorGap = PetTokens.space4
}

enum PetSize: String, CaseIterable {
    case small = "S", medium = "M", large = "L"

    var deskHeight: CGFloat {
        switch self {
        case .small: 60
        case .medium: 110
        case .large: 180
        }
    }

    var previewScale: CGFloat {
        switch self {
        case .small: 3
        case .medium: 4
        case .large: 5
        }
    }
}
