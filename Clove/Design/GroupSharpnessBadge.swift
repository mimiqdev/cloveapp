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

    struct PixelGrid: Equatable, Sendable {
        let displayScale: CGFloat
        let strokeWidth: CGFloat
        private let centerOffsetPixels: CGFloat

        init(scaleFactor: CGFloat, displayScale: CGFloat) {
            let safeScale = max(displayScale, 1)
            self.displayScale = safeScale
            let rawLineWidth = 1.35 * scaleFactor
            let pixelCount = max(1, (rawLineWidth * safeScale).rounded())
            self.strokeWidth = pixelCount / safeScale
            self.centerOffsetPixels = Int(pixelCount).isMultiple(of: 2) ? 0 : 0.5
        }

        func snapStrokeCoordinate(_ coordinate: CGFloat) -> CGFloat {
            let pixels =
                (coordinate * displayScale - centerOffsetPixels).rounded() + centerOffsetPixels
            return pixels / displayScale
        }
    }

    let advisory: GroupSharpnessAdvisory
    var size: Size = .standard

    @Environment(\.cloveTheme) private var theme
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        if Self.showsBadge(for: advisory) {
            Canvas { context, canvasSize in
                let backing = CGRect(origin: .zero, size: canvasSize)
                let insetX = (backing.width - size.glyphDimension) / 2
                let insetY = (backing.height - size.glyphDimension) / 2
                let glyphRect = CGRect(
                    x: backing.minX + insetX,
                    y: backing.minY + insetY,
                    width: size.glyphDimension,
                    height: size.glyphDimension
                )
                let grid = Self.pixelGrid(for: glyphRect, displayScale: displayScale)
                let strokeStyle = StrokeStyle(
                    lineWidth: grid.strokeWidth,
                    lineCap: .round,
                    lineJoin: .round
                )

                switch advisory {
                case .best:
                    let tint = Self.bestTint(for: theme.appearance)
                    context.stroke(
                        Self.bracketPath(in: glyphRect, grid: grid),
                        with: .color(tint),
                        style: strokeStyle
                    )
                    context.fill(
                        Self.centerDotPath(in: glyphRect),
                        with: .color(tint)
                    )

                case .soft:
                    let secondary = theme.tokens[.secondaryText].color
                    context.stroke(
                        Self.bracketPath(in: glyphRect, grid: grid),
                        with: .color(secondary.opacity(0.72)),
                        style: strokeStyle
                    )
                    context.stroke(
                        Self.softOffsetLinesPath(in: glyphRect, grid: grid),
                        with: .color(secondary.opacity(0.65)),
                        style: strokeStyle
                    )

                case .neutral:
                    break
                }
            }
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

    static func pixelGrid(for rect: CGRect, displayScale: CGFloat = 2) -> PixelGrid {
        let scale = min(rect.width, rect.height) / 16
        return PixelGrid(scaleFactor: scale, displayScale: displayScale)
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

    /// Four rounded camera corner brackets mapped from the canonical `16 × 16` reticle grid
    /// with straight legs snapped symmetrically onto the device pixel grid.
    static func bracketPath(in rect: CGRect, grid: PixelGrid? = nil) -> Path {
        let scale = min(rect.width, rect.height) / 16
        let resolvedGrid = grid ?? PixelGrid(scaleFactor: scale, displayScale: 2)

        let leftX = resolvedGrid.snapStrokeCoordinate(rect.minX + 2.25 * scale)
        let rightX = rect.minX + rect.maxX - leftX
        let topY = resolvedGrid.snapStrokeCoordinate(rect.minY + 2.25 * scale)
        let bottomY = rect.minY + rect.maxY - topY

        let leftTipX = resolvedGrid.snapStrokeCoordinate(rect.minX + 5.25 * scale)
        let rightTipX = rect.minX + rect.maxX - leftTipX
        let topTipY = resolvedGrid.snapStrokeCoordinate(rect.minY + 5.25 * scale)
        let bottomTipY = rect.minY + rect.maxY - topTipY

        let cornerRadius = 0.5 * scale

        var path = Path()
        // Top-left: M2.25 5.25 V2.75 Q2.25 2.25 2.75 2.25 H5.25
        path.move(to: CGPoint(x: leftX, y: topTipY))
        path.addLine(to: CGPoint(x: leftX, y: topY + cornerRadius))
        path.addQuadCurve(
            to: CGPoint(x: leftX + cornerRadius, y: topY),
            control: CGPoint(x: leftX, y: topY)
        )
        path.addLine(to: CGPoint(x: leftTipX, y: topY))

        // Top-right
        path.move(to: CGPoint(x: rightX, y: topTipY))
        path.addLine(to: CGPoint(x: rightX, y: topY + cornerRadius))
        path.addQuadCurve(
            to: CGPoint(x: rightX - cornerRadius, y: topY),
            control: CGPoint(x: rightX, y: topY)
        )
        path.addLine(to: CGPoint(x: rightTipX, y: topY))

        // Bottom-left
        path.move(to: CGPoint(x: leftX, y: bottomTipY))
        path.addLine(to: CGPoint(x: leftX, y: bottomY - cornerRadius))
        path.addQuadCurve(
            to: CGPoint(x: leftX + cornerRadius, y: bottomY),
            control: CGPoint(x: leftX, y: bottomY)
        )
        path.addLine(to: CGPoint(x: leftTipX, y: bottomY))

        // Bottom-right
        path.move(to: CGPoint(x: rightX, y: bottomTipY))
        path.addLine(to: CGPoint(x: rightX, y: bottomY - cornerRadius))
        path.addQuadCurve(
            to: CGPoint(x: rightX - cornerRadius, y: bottomY),
            control: CGPoint(x: rightX, y: bottomY)
        )
        path.addLine(to: CGPoint(x: rightTipX, y: bottomY))

        return path
    }

    static func centerDotPath(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 16
        let radius = 2.35 * scale
        let center = CGPoint(x: rect.midX, y: rect.midY)
        return Path(
            ellipseIn: CGRect(
                x: center.x - radius,
                y: center.y - radius,
                width: radius * 2,
                height: radius * 2
            )
        )
    }

    static func softOffsetLinesPath(in rect: CGRect, grid: PixelGrid? = nil) -> Path {
        let scale = min(rect.width, rect.height) / 16
        let resolvedGrid = grid ?? PixelGrid(scaleFactor: scale, displayScale: 2)

        let leftX = resolvedGrid.snapStrokeCoordinate(rect.minX + 6.35 * scale)
        let rightX = rect.minX + rect.maxX - leftX
        let leftTopY = resolvedGrid.snapStrokeCoordinate(rect.minY + 5.3 * scale)
        let leftBottomY = resolvedGrid.snapStrokeCoordinate(rect.minY + 9.7 * scale)
        let rightTopY = rect.minY + rect.maxY - leftBottomY
        let rightBottomY = rect.minY + rect.maxY - leftTopY

        var path = Path()
        path.move(to: CGPoint(x: leftX, y: leftTopY))
        path.addLine(to: CGPoint(x: leftX, y: leftBottomY))

        path.move(to: CGPoint(x: rightX, y: rightTopY))
        path.addLine(to: CGPoint(x: rightX, y: rightBottomY))
        return path
    }
}
