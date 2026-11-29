/// Direction of a 90° viewer-space rotation.
public enum RotationDirection: Hashable, Sendable {
    case clockwise
    case counterClockwise
}

/// Standard EXIF/TIFF image orientation (`1...8`) representing the dihedral group D4.
///
/// Each value identifies the storage-to-display coordinate transform applied to raw sensor or
/// raster pixels: `1, 6, 3, 8` are pure rotations (0°, 90° CW, 180°, 270° CW) and `2, 7, 4, 5`
/// are horizontal mirrors rotated by 0°, 90° CW, 180°, and 270° CW respectively.
public enum PhotoOrientation: Int, CaseIterable, Hashable, Codable, Sendable {
    case up = 1
    case upMirrored = 2
    case down = 3
    case downMirrored = 4
    case leftMirrored = 5
    case right = 6
    case rightMirrored = 7
    case left = 8

    /// Whether this orientation includes a reflection (mirrored handedness).
    public var isMirrored: Bool {
        switch self {
        case .upMirrored, .downMirrored, .leftMirrored, .rightMirrored:
            true
        case .up, .down, .right, .left:
            false
        }
    }

    /// Whether this orientation swaps pixel width and height relative to storage axes (`5...8`).
    public var swapsAxes: Bool {
        switch self {
        case .leftMirrored, .right, .rightMirrored, .left:
            true
        case .up, .upMirrored, .down, .downMirrored:
            false
        }
    }

    /// The orientation after rotating the displayed image 90° clockwise in viewer space.
    public func rotatedClockwise() -> PhotoOrientation {
        switch self {
        case .up: .right
        case .right: .down
        case .down: .left
        case .left: .up
        case .upMirrored: .rightMirrored
        case .rightMirrored: .downMirrored
        case .downMirrored: .leftMirrored
        case .leftMirrored: .upMirrored
        }
    }

    /// The orientation after rotating the displayed image 90° counter-clockwise in viewer space.
    public func rotatedCounterClockwise() -> PhotoOrientation {
        switch self {
        case .up: .left
        case .left: .down
        case .down: .right
        case .right: .up
        case .upMirrored: .leftMirrored
        case .leftMirrored: .downMirrored
        case .downMirrored: .rightMirrored
        case .rightMirrored: .upMirrored
        }
    }

    /// The orientation after rotating the displayed image 90° in `direction`.
    public func rotated(_ direction: RotationDirection) -> PhotoOrientation {
        switch direction {
        case .clockwise: rotatedClockwise()
        case .counterClockwise: rotatedCounterClockwise()
        }
    }

    /// The number of 90° clockwise turns (`0...3`) needed to reach `self` from `base`,
    /// or `nil` when `self` and `base` differ in mirror parity.
    public func quarterTurnsClockwise(from base: PhotoOrientation) -> Int? {
        var candidate = base
        for turns in 0..<4 {
            if candidate == self { return turns }
            candidate = candidate.rotatedClockwise()
        }
        return nil
    }

    /// Resolves the effective display orientation from an optional override and the file's EXIF base.
    public static func effective(
        override: PhotoOrientation?,
        exifBase: PhotoOrientation
    ) -> PhotoOrientation {
        override ?? exifBase
    }
}
