import CloveCore
import CoreGraphics
import SwiftUI
import Testing

@testable import Clove

@MainActor
struct CloveMotionTests {
    @Test func reduceMotionCollapsesCurvesToInstant() {
        #expect(CloveMotion.micro(reduceMotion: false) != nil)
        #expect(CloveMotion.chrome(reduceMotion: false) != nil)
        #expect(CloveMotion.progress(reduceMotion: false) != nil)
        #expect(CloveMotion.focusArrival(reduceMotion: false) != nil)

        #expect(CloveMotion.micro(reduceMotion: true) == nil)
        #expect(CloveMotion.chrome(reduceMotion: true) == nil)
        #expect(CloveMotion.progress(reduceMotion: true) == nil)
        #expect(CloveMotion.focusArrival(reduceMotion: true) == nil)
    }

    @Test func shouldAnimateMarkChangeOnlyForSettledPhotoOrStandaloneControl() {
        let folder = FolderIdentity(rawValue: "test")
        let photoA = PhotoIdentity(folderID: folder, relativeFolderPath: "", stem: "A")
        let photoB = PhotoIdentity(folderID: folder, relativeFolderPath: "", stem: "B")

        #expect(CloveMotion.shouldAnimateMarkChange(settledPhotoID: photoA, currentPhotoID: photoA))
        #expect(
            !CloveMotion.shouldAnimateMarkChange(settledPhotoID: photoA, currentPhotoID: photoB))
        #expect(
            !CloveMotion.shouldAnimateMarkChange(settledPhotoID: nil, currentPhotoID: photoA))
        #expect(
            CloveMotion.shouldAnimateMarkChange(
                settledPhotoID: nil as PhotoIdentity?, currentPhotoID: nil))
        #expect(
            CloveMotion.shouldAnimateMarkChange(settledPhotoID: photoA, currentPhotoID: nil))
    }
}
