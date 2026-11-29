import CloveCore
import CloveImaging
import SwiftUI

/// Pixel-aligned vector badge signaling within-group relative focus sharpness on Group Focus
/// filmstrip tiles (#383 Stage 2).
///
/// Always strictly advisory — rendered with ``Color/clove/surface/glass`` backing and never hits
/// VoiceOver separately (`DetailPhotoFrame` and `DetailFilmstrip` expose the localized copy).
struct GroupSharpnessBadge: View {
    enum Size: Equatable, Sendable {
        /// Standard `54 × 60 pt` filmstrip tile.
        case standard
        /// Compact `48 × 48 pt` filmstrip tile.
        case compact

        var backingDimension: CGFloat {
            switch self {
            case .standard: 16
            case .compact: 14
            }
        }

        var glyphDimension: CGFloat {
            switch self {
            case .standard: 12
            case .compact: 10.5
            }
        }

        var cornerRadius: CGFloat {
            switch self {
            case .standard: 4
            case .compact: 3.5
            }
        }

        var inset: CGFloat {
            switch self {
            case .standard: 3
            case .compact: 2
            }
        }
    }

    let advisory: GroupSharpnessAdvisory
    var size: Size = .standard

    @Environment(\.cloveTheme) private var theme

    var body: some View {
        if Self.showsBadge(for: advisory) {
            Canvas { context, canvasSize in
                let rect = CGRect(origin: .zero, size: canvasSize)
                let scale = min(canvasSize.width, canvasSize.height) / 16
                let strokeStyle = StrokeStyle(
                    lineWidth: 1.35 * scale,
                    lineCap: .round,
                    lineJoin: .round
                )

                switch advisory {
                case .best:
                    let tint = Self.bestTint(for: theme.appearance)
                    context.stroke(
                        Self.bracketPath(in: rect),
                        with: .color(tint),
                        style: strokeStyle
                    )
                    context.fill(
                        Self.centerDotPath(in: rect),
                        with: .color(tint)
                    )

                case .soft:
                    let secondary = theme.tokens[.secondaryText].color
                    context.stroke(
                        Self.bracketPath(in: rect),
                        with: .color(secondary.opacity(0.72)),
                        style: strokeStyle
                    )
                    context.stroke(
                        Self.softOffsetLinesPath(in: rect),
                        with: .color(secondary.opacity(0.65)),
                        style: strokeStyle
                    )

                case .neutral:
                    break
                }
            }
            .frame(width: size.glyphDimension, height: size.glyphDimension)
            .frame(width: size.backingDimension, height: size.backingDimension)
            .background(
                Color.clove.surface.glass,
                in: RoundedRectangle(cornerRadius: size.cornerRadius)
            )
            .shadow(color: .black.opacity(0.22), radius: 0.75, y: 0.5)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    static func showsBadge(for advisory: GroupSharpnessAdvisory) -> Bool {
        switch advisory {
        case .best, .soft: true
        case .neutral: false
        }
    }

    static func bestTint(for appearance: ThemeAppearance) -> Color {
        switch appearance {
        case .dark: ThemeColour(hex: 0x34D399).color
        case .light: ThemeColour(hex: 0x16803C).color
        }
    }

    /// Four rounded camera corner brackets mapped from the canonical `16 × 16` reticle grid.
    static func bracketPath(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 16
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * scale, y: rect.minY + y * scale)
        }

        var path = Path()
        // Top-left: M2.25 5.25 V2.75 Q2.25 2.25 2.75 2.25 H5.25
        path.move(to: point(2.25, 5.25))
        path.addLine(to: point(2.25, 2.75))
        path.addQuadCurve(to: point(2.75, 2.25), control: point(2.25, 2.25))
        path.addLine(to: point(5.25, 2.25))

        // Top-right
        path.move(to: point(13.75, 5.25))
        path.addLine(to: point(13.75, 2.75))
        path.addQuadCurve(to: point(13.25, 2.25), control: point(13.75, 2.25))
        path.addLine(to: point(10.75, 2.25))

        // Bottom-left
        path.move(to: point(2.25, 10.75))
        path.addLine(to: point(2.25, 13.25))
        path.addQuadCurve(to: point(2.75, 13.75), control: point(2.25, 13.75))
        path.addLine(to: point(5.25, 13.75))

        // Bottom-right
        path.move(to: point(13.75, 10.75))
        path.addLine(to: point(13.75, 13.25))
        path.addQuadCurve(to: point(13.25, 13.75), control: point(13.75, 13.75))
        path.addLine(to: point(10.75, 13.75))

        return path
    }

    static func centerDotPath(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 16
        let radius = 2.35 * scale
        let center = CGPoint(x: rect.minX + 8 * scale, y: rect.minY + 8 * scale)
        return Path(
            ellipseIn: CGRect(
                x: center.x - radius,
                y: center.y - radius,
                width: radius * 2,
                height: radius * 2
            )
        )
    }

    static func softOffsetLinesPath(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 16
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * scale, y: rect.minY + y * scale)
        }

        var path = Path()
        path.move(to: point(6.35, 5.3))
        path.addLine(to: point(6.35, 9.7))

        path.move(to: point(9.65, 6.3))
        path.addLine(to: point(9.65, 10.7))
        return path
    }
}
