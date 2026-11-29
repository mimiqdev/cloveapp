import Testing

import CloveCore

@Suite("Photo orientation and D4 transitions")
struct PhotoOrientationTests {
    private struct Matrix2x2: Equatable {
        let a: Int
        let b: Int
        let c: Int
        let d: Int

        static func * (lhs: Matrix2x2, rhs: Matrix2x2) -> Matrix2x2 {
            Matrix2x2(
                a: lhs.a * rhs.a + lhs.b * rhs.c,
                b: lhs.a * rhs.b + lhs.b * rhs.d,
                c: lhs.c * rhs.a + lhs.d * rhs.c,
                d: lhs.c * rhs.b + lhs.d * rhs.d)
        }
    }

    // Standard EXIF storage-to-display matrices M(o) in top-left-origin (+x right, +y down) coords.
    private static func matrix(for orientation: PhotoOrientation) -> Matrix2x2 {
        switch orientation {
        case .up: Matrix2x2(a: 1, b: 0, c: 0, d: 1)
        case .upMirrored: Matrix2x2(a: -1, b: 0, c: 0, d: 1)
        case .down: Matrix2x2(a: -1, b: 0, c: 0, d: -1)
        case .downMirrored: Matrix2x2(a: 1, b: 0, c: 0, d: -1)
        case .leftMirrored: Matrix2x2(a: 0, b: 1, c: 1, d: 0)
        case .right: Matrix2x2(a: 0, b: -1, c: 1, d: 0)
        case .rightMirrored: Matrix2x2(a: 0, b: -1, c: -1, d: 0)
        case .left: Matrix2x2(a: 0, b: 1, c: -1, d: 0)
        }
    }

    // 90° clockwise rotation in viewer space (top-left origin): (x, y) -> (-y, x).
    private static let rCW = Matrix2x2(a: 0, b: -1, c: 1, d: 0)
    // 90° counter-clockwise rotation in viewer space (top-left origin): (x, y) -> (y, -x).
    private static let rCCW = Matrix2x2(a: 0, b: 1, c: -1, d: 0)

    @Test func rawValuesMatchExifSpecification() {
        #expect(PhotoOrientation.up.rawValue == 1)
        #expect(PhotoOrientation.upMirrored.rawValue == 2)
        #expect(PhotoOrientation.down.rawValue == 3)
        #expect(PhotoOrientation.downMirrored.rawValue == 4)
        #expect(PhotoOrientation.leftMirrored.rawValue == 5)
        #expect(PhotoOrientation.right.rawValue == 6)
        #expect(PhotoOrientation.rightMirrored.rawValue == 7)
        #expect(PhotoOrientation.left.rawValue == 8)
        #expect(PhotoOrientation.allCases.count == 8)
    }

    @Test(arguments: PhotoOrientation.allCases)
    func clockwiseAndCounterClockwiseMatchExactMatrixComposition(orientation: PhotoOrientation) {
        let m = Self.matrix(for: orientation)

        let cw = orientation.rotatedClockwise()
        #expect(orientation.rotated(.clockwise) == cw)
        #expect(Self.rCW * m == Self.matrix(for: cw))

        let ccw = orientation.rotatedCounterClockwise()
        #expect(orientation.rotated(.counterClockwise) == ccw)
        #expect(Self.rCCW * m == Self.matrix(for: ccw))

        // CW and CCW are exact inverses and have order 4.
        #expect(cw.rotatedCounterClockwise() == orientation)
        #expect(ccw.rotatedClockwise() == orientation)
        #expect(cw.rotatedClockwise().rotatedClockwise().rotatedClockwise() == orientation)
        #expect(
            ccw.rotatedCounterClockwise().rotatedCounterClockwise().rotatedCounterClockwise()
                == orientation)
    }

    @Test func nonMirroredAndMirroredCyclesMatchExpectedValues() {
        #expect(PhotoOrientation.up.rotatedClockwise() == .right)
        #expect(PhotoOrientation.right.rotatedClockwise() == .down)
        #expect(PhotoOrientation.down.rotatedClockwise() == .left)
        #expect(PhotoOrientation.left.rotatedClockwise() == .up)

        #expect(PhotoOrientation.upMirrored.rotatedClockwise() == .rightMirrored)
        #expect(PhotoOrientation.rightMirrored.rotatedClockwise() == .downMirrored)
        #expect(PhotoOrientation.downMirrored.rotatedClockwise() == .leftMirrored)
        #expect(PhotoOrientation.leftMirrored.rotatedClockwise() == .upMirrored)

        #expect(PhotoOrientation.up.rotatedCounterClockwise() == .left)
        #expect(PhotoOrientation.left.rotatedCounterClockwise() == .down)
        #expect(PhotoOrientation.down.rotatedCounterClockwise() == .right)
        #expect(PhotoOrientation.right.rotatedCounterClockwise() == .up)

        #expect(PhotoOrientation.upMirrored.rotatedCounterClockwise() == .leftMirrored)
        #expect(PhotoOrientation.leftMirrored.rotatedCounterClockwise() == .downMirrored)
        #expect(PhotoOrientation.downMirrored.rotatedCounterClockwise() == .rightMirrored)
        #expect(PhotoOrientation.rightMirrored.rotatedCounterClockwise() == .upMirrored)
    }

    @Test func swapsAxesAndIsMirroredClassifyAllEightCases() {
        for orientation in PhotoOrientation.allCases {
            #expect(orientation.swapsAxes == (5...8).contains(orientation.rawValue))
            #expect(orientation.isMirrored == [2, 4, 5, 7].contains(orientation.rawValue))
        }
    }

    @Test func quarterTurnsClockwiseMatchesParityAndGroupActionAcrossAllPairs() {
        for base in PhotoOrientation.allCases {
            for target in PhotoOrientation.allCases {
                let turns = target.quarterTurnsClockwise(from: base)
                if base.isMirrored != target.isMirrored {
                    #expect(turns == nil)
                } else if let count = turns {
                    #expect((0...3).contains(count))
                    var stepped = base
                    for _ in 0..<count { stepped = stepped.rotatedClockwise() }
                    #expect(stepped == target)
                } else {
                    Issue.record("Expected non-nil quarter turns for \(base) -> \(target)")
                }
            }
        }
    }

    @Test func effectiveOrientationFallsBackToExifBaseOnlyWhenOverrideIsNil() {
        for base in PhotoOrientation.allCases {
            #expect(PhotoOrientation.effective(override: nil, exifBase: base) == base)
            for override in PhotoOrientation.allCases {
                #expect(PhotoOrientation.effective(override: override, exifBase: base) == override)
            }
        }
    }
}
