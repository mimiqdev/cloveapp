import Foundation
import Testing

import CloveCore

@Suite("XMP tiff:Orientation")
struct XMPOrientationTests {
    @Test(arguments: PhotoOrientation.allCases)
    func readsOrientationInAttributeAndElementForm(orientation: PhotoOrientation) throws {
        let attrPacket = xmpDescriptionPacket(
            namespaces: """
                xmlns:xmp="http://ns.adobe.com/xap/1.0/"
                  xmlns:tiff="http://ns.adobe.com/tiff/1.0/"
                """,
            attributes: "tiff:Orientation=\"\(orientation.rawValue)\"")
        #expect(try xmpCodec.read(attrPacket).orientation == .oriented(orientation))

        let elemPacket = xmpDescriptionPacket(
            namespaces: """
                xmlns:xmp="http://ns.adobe.com/xap/1.0/"
                  xmlns:tiff="http://ns.adobe.com/tiff/1.0/"
                """,
            body: "<tiff:Orientation>\n  \(orientation.rawValue)\n</tiff:Orientation>")
        #expect(try xmpCodec.read(elemPacket).orientation == .oriented(orientation))
    }

    @Test func readsOrientationByTiffNamespaceURIAndIgnoresImpostorPrefix() throws {
        let aliased = xmpDescriptionPacket(
            namespaces: "xmlns:exif=\"http://ns.adobe.com/tiff/1.0/\"",
            attributes: "exif:Orientation=\"8\"")
        #expect(try xmpCodec.read(aliased).orientation == .oriented(.left))

        let impostor = xmpDescriptionPacket(
            namespaces: "xmlns:tiff=\"https://example.com/not-tiff/\"",
            attributes: "tiff:Orientation=\"6\"")
        #expect(try xmpCodec.read(impostor).orientation == .unset)
    }

    @Test(arguments: [0, -1, 9, 42])
    func preservesExternalOutOfRangeOrientationValuesWhenUntouched(value: Int) throws {
        let packet = xmpDescriptionPacket(
            namespaces: """
                xmlns:xmp="http://ns.adobe.com/xap/1.0/"
                  xmlns:tiff="http://ns.adobe.com/tiff/1.0/"
                """,
            attributes: "tiff:Orientation=\"\(value)\" xmp:Rating=\"2\"")
        let readMarks = try xmpCodec.read(packet)
        #expect(readMarks.orientation == .external(value))
        #expect(readMarks.orientation.orientation == nil)
        #expect(readMarks.orientation.externalValue == value)

        let ratingChanged = try xmpCodec.write(
            .rating(try #require(Rating(rawValue: 4))), into: packet)
        let text = String(decoding: ratingChanged, as: UTF8.self)
        #expect(text.contains("tiff:Orientation=\"\(value)\""))
        #expect(try xmpCodec.read(ratingChanged).orientation == .external(value))
        #expect(
            try XMPPreservation.outsideOwnedMarks(packet)
                == XMPPreservation.outsideOwnedMarks(ratingChanged))

        let replaced = try xmpCodec.write(.orientation(.right), into: ratingChanged)
        #expect(try xmpCodec.read(replaced).orientation == .oriented(.right))

        let cleared = try xmpCodec.write(.orientation(nil), into: ratingChanged)
        #expect(try xmpCodec.read(cleared).orientation == .unset)
        #expect(!String(decoding: cleared, as: UTF8.self).contains("tiff:Orientation"))
    }

    @Test func refusesMalformedDuplicateMisplacedAndQualifiedOrientations() throws {
        for bad in ["abc", "6.0", "", "right"] {
            let packet = xmpDescriptionPacket(
                namespaces: "xmlns:tiff=\"http://ns.adobe.com/tiff/1.0/\"",
                body: "<tiff:Orientation>\(bad)</tiff:Orientation>")
            #expect(xmpError { _ = try xmpCodec.read(packet) } == .invalidOrientation(bad))
        }

        let selfClosing = xmpDescriptionPacket(
            namespaces: "xmlns:tiff=\"http://ns.adobe.com/tiff/1.0/\"",
            body: "<tiff:Orientation/>")
        #expect(xmpError { _ = try xmpCodec.read(selfClosing) } == .invalidOrientation(""))

        let duplicate = xmpDescriptionPacket(
            namespaces: "xmlns:tiff=\"http://ns.adobe.com/tiff/1.0/\"",
            attributes: "tiff:Orientation=\"1\"",
            body: "<tiff:Orientation>6</tiff:Orientation>")
        #expect(xmpError { _ = try xmpCodec.read(duplicate) } == .duplicateMark(.orientation))

        let qualified = xmpDescriptionPacket(
            namespaces: "xmlns:tiff=\"http://ns.adobe.com/tiff/1.0/\"",
            body:
                "<tiff:Orientation rdf:datatype=\"http://www.w3.org/2001/XMLSchema#integer\">6</tiff:Orientation>"
        )
        #expect(xmpError { _ = try xmpCodec.read(qualified) } == .qualifiedMark(.orientation))

        let misplaced = xmpDescriptionPacket(
            namespaces: """
                xmlns:tiff="http://ns.adobe.com/tiff/1.0/"
                  xmlns:acme="https://example.com/acme/"
                """,
            body: "<acme:Group><tiff:Orientation>6</tiff:Orientation></acme:Group>")
        #expect(xmpError { _ = try xmpCodec.read(misplaced) } == .misplacedMark(.orientation))

        let severalDescriptions = xmpPacket(
            """
              <rdf:Description rdf:about="" xmlns:tiff="http://ns.adobe.com/tiff/1.0/" tiff:Orientation="1"/>
              <rdf:Description rdf:about="" xmlns:tiff="http://ns.adobe.com/tiff/1.0/" tiff:Orientation="6"/>
            """)
        #expect(
            xmpError { _ = try xmpCodec.read(severalDescriptions) } == .marksInSeveralDescriptions)
    }

    @Test(arguments: [
        "capture-one.xmp",
        "lightroom-full.xmp",
        "photo-mechanic.xmp",
        "custom-namespace-nested.xmp",
        "empty-description.xmp",
        "rating-minus-one.xmp",
    ])
    func writesReplacesAndClearsOrientationPreservingAllOtherBytes(fixture: String) throws {
        let original = try Data(
            contentsOf: XMPTestFixtures.repositoryRoot.appendingPathComponent(
                "fixtures/xmp/\(fixture)"))
        let before = try xmpCodec.read(original)

        let rotated = try xmpCodec.write(.orientation(.right), into: original)
        let afterRotate = try xmpCodec.read(rotated)
        #expect(afterRotate.orientation == .oriented(.right))
        #expect(afterRotate.rating == before.rating)
        #expect(afterRotate.label == before.label)
        #expect(afterRotate.keywords == before.keywords)
        #expect(
            try XMPPreservation.outsideOwnedMarks(original)
                == XMPPreservation.outsideOwnedMarks(rotated))
        let interopRotated = try #require(
            XMPImageIOReader.marks(from: rotated), "\(fixture) refused by ImageIO")
        #expect(interopRotated.orientation == "6")
        #expect(interopRotated.keywords == before.keywords)

        // Photo Mechanic already declares xmlns:tiff for tiff:Make/tiff:Model — ensure no duplicate xmlns:tiff.
        let rotatedText = String(decoding: rotated, as: UTF8.self)
        #expect(rotatedText.components(separatedBy: "xmlns:tiff=").count <= 2)

        // Rotate again to .down (3)
        let rotatedDown = try xmpCodec.write(.orientation(.down), into: rotated)
        #expect(try xmpCodec.read(rotatedDown).orientation == .oriented(.down))
        #expect(
            try XMPPreservation.outsideOwnedMarks(original)
                == XMPPreservation.outsideOwnedMarks(rotatedDown))

        // Clear orientation back to unset
        let cleared = try xmpCodec.write(.orientation(nil), into: rotatedDown)
        let afterClear = try xmpCodec.read(cleared)
        #expect(afterClear.orientation == .unset)
        #expect(afterClear.rating == before.rating)
        #expect(afterClear.label == before.label)
        #expect(afterClear.keywords == before.keywords)
        #expect(
            try XMPPreservation.outsideOwnedMarks(original)
                == XMPPreservation.outsideOwnedMarks(cleared))
        if XMPImageIOReader.marks(from: original) != nil {
            let interopCleared = try #require(XMPImageIOReader.marks(from: cleared))
            #expect(interopCleared.orientation == nil)
        }
    }

    @Test func avoidsNamespacePrefixCollisionWhenInsertingOrientation() throws {
        let packet = xmpDescriptionPacket(
            namespaces: """
                xmlns:xmp="http://ns.adobe.com/xap/1.0/"
                  xmlns:tiff="https://example.com/custom-tiff/"
                """,
            attributes: "tiff:custom=\"keep\"")
        let output = try xmpCodec.write(.orientation(.left), into: packet)
        #expect(try xmpCodec.read(output).orientation == .oriented(.left))
        #expect(String(decoding: output, as: UTF8.self).contains("tiff:custom=\"keep\""))
        let interop = try #require(XMPImageIOReader.marks(from: output))
        #expect(interop.orientation == "8")
    }

    @Test func reusesExistingAliasedTiffPrefixAndHandlesNoOpWrites() throws {
        let aliased = xmpDescriptionPacket(
            namespaces: """
                xmlns:xmp="http://ns.adobe.com/xap/1.0/"
                  xmlns:myTiff="http://ns.adobe.com/tiff/1.0/"
                """,
            body: "<myTiff:Make>Sony</myTiff:Make>")
        let inserted = try xmpCodec.write(.orientation(.right), into: aliased)
        let text = String(decoding: inserted, as: UTF8.self)
        #expect(text.contains("<myTiff:Orientation>6</myTiff:Orientation>"))
        #expect(try xmpCodec.read(inserted).orientation == .oriented(.right))

        // Writing the exact same orientation keeps bytes identical.
        #expect(try xmpCodec.write(.orientation(.right), into: inserted) == inserted)
        // Clearing an absent orientation keeps bytes identical.
        #expect(try xmpCodec.write(.orientation(nil), into: aliased) == aliased)
    }

    @Test func createsNewPacketWithAndWithoutOrientation() throws {
        let withOrientation = try xmpCodec.write(.orientation(.right), into: nil)
        let withText = String(decoding: withOrientation, as: UTF8.self)
        #expect(withText.contains("xmlns:tiff=\"http://ns.adobe.com/tiff/1.0/\""))
        #expect(withText.contains("<tiff:Orientation>6</tiff:Orientation>"))
        #expect(try xmpCodec.read(withOrientation).orientation == .oriented(.right))
        let interop = try #require(XMPImageIOReader.marks(from: withOrientation))
        #expect(interop.orientation == "6")

        let clearedPacket = try xmpCodec.write(.orientation(nil), into: nil)
        let clearedText = String(decoding: clearedPacket, as: UTF8.self)
        #expect(!clearedText.contains("tiff:Orientation"))
        #expect(!clearedText.contains("xmlns:tiff"))
        #expect(try xmpCodec.read(clearedPacket).orientation == .unset)
    }

    @Test func restoresExternalOrientationValueVerbatim() throws {
        let externalPacket = try xmpCodec.write(
            XMPEdit(orientation: .set(.external(9))), into: nil)
        #expect(try xmpCodec.read(externalPacket).orientation == .external(9))
        let rotated = try xmpCodec.write(.orientation(.right), into: externalPacket)
        #expect(try xmpCodec.read(rotated).orientation == .oriented(.right))
        let restored = try xmpCodec.write(
            XMPEdit(orientation: .set(.external(9))), into: rotated)
        #expect(try xmpCodec.read(restored).orientation == .external(9))
        #expect(
            String(decoding: restored, as: UTF8.self).contains(
                "<tiff:Orientation>9</tiff:Orientation>"))
    }
}
