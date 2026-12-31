import UIKit
import XCTest
@testable import YuBing

final class TabletPresentationTests: XCTestCase {
    func testVolumeStaysAboveTranslationRowWhenTitleWraps() {
        for size in [CGSize(width: 1024, height: 720), CGSize(width: 768, height: 1024)] {
            for height in [CGFloat(280), 312] {
                let layout = NowPlayingTabletLayout(viewport: size, controlsHeight: height)
                let controlsEnd = NowPlayingTabletLayout.chromeHeight + layout.artworkTopInset
                    + layout.artworkSize + layout.metadataTopInset + height
                let bottomBarTop = size.height - NowPlayingTabletLayout.bottomBarHeight
                XCTAssertGreaterThanOrEqual(bottomBarTop - controlsEnd, 24)
            }
        }
    }

    func testShortPlayerScrollsAboveBottomBar() {
        for split in [true, false] {
            let layout = NowPlayingTabletLayout(
                viewport: CGSize(width: 640, height: 420), fillsRegion: split, controlsHeight: 350
            )
            XCTAssertGreaterThan(layout.artworkSize + layout.controlsHeight, layout.playerViewportHeight)
            XCTAssertEqual(layout.contentHeight - layout.playerViewportHeight, 24)
        }
    }

    @MainActor
    func testAlbumUsesCoverBrightnessAndNeverCachesMissingCoverAppearance() async throws {
        let provider = ArtworkAccentColorProvider.shared
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        defer { try? FileManager.default.removeItem(at: url) }
        for dark in [true, false] {
            let fallback = await provider.detailPalette(for: url, fallbackPrefersDarkAppearance: dark)
            XCTAssertEqual(fallback.prefersDarkAppearance, dark)
            XCTAssertNil(ArtworkAccentColorProvider.cachedDetailAssets(for: url))
        }

        for dark in [true, false] {
            let cover = url.deletingPathExtension().appendingPathExtension(dark ? "dark.png" : "light.png")
            defer { try? FileManager.default.removeItem(at: cover) }
            let bounds = CGRect(x: 0, y: 0, width: 32, height: 32)
            let data = UIGraphicsImageRenderer(bounds: bounds).pngData { ctx in
                (dark ? UIColor.black : UIColor.white).setFill()
                ctx.fill(bounds)
            }
            try data.write(to: cover)
            let palette = await provider.detailPalette(for: cover, fallbackPrefersDarkAppearance: !dark)
            XCTAssertEqual(palette.prefersDarkAppearance, dark)
            XCTAssertEqual(ArtworkAccentColorProvider.cachedDetailAssets(for: cover)?.palette, palette)
        }
    }
}
