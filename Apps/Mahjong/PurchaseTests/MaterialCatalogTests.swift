import AVFAudio
import CoreHaptics
import FuzhouCore
import SwiftUI
import XCTest
@testable import FuzhouMahjong

@MainActor
final class MaterialCatalogTests: XCTestCase {
    func testContactHapticsVaryAcrossMaterials() throws {
        let materials = Set(TileMaterialStyle.allCases.map(\.material))
        let surfaces = Set(BoardStyle.allCases.map(\.surface))

        let contacts: [(TableImpact, Int)] = [(.draw, 1), (.discard, 2), (.shuffle, 4), (.sweep, 2),
                                              (.meld, 3), (.kong, 4)]
        for (impact, pulseCount) in contacts {
            var patterns: Set<[TableHapticPulse]> = []
            for tile in materials {
                for surface in surfaces {
                    let pulses = impact.pulses(for: TableFeedbackProfile(tile: tile, surface: surface))
                    XCTAssertEqual(pulses.count, pulseCount)
                    XCTAssertTrue(pulses.allSatisfy {
                        (0...1).contains($0.intensity) && (0...1).contains($0.sharpness) && $0.time >= 0
                    })
                    XCTAssertTrue(zip(pulses, pulses.dropFirst()).allSatisfy { $0.time < $1.time })
                    _ = try CHHapticPattern(events: pulses.map(\.event), parameters: [])
                    patterns.insert(pulses)
                }
            }
            XCTAssertEqual(patterns.count, 15)
        }
    }

    func testDrawIsSilentAndEachMeldUsesItsContactSound() {
        XCTAssertNil(TableImpact.draw.sound)
        XCTAssertEqual(TableImpact(meld: .chow).sound, .meld)
        XCTAssertEqual(TableImpact(meld: .pung).sound, .meld)
        XCTAssertEqual(TableImpact(meld: .openKong).sound, .kong)
        XCTAssertEqual(TableImpact(meld: .concealedKong).sound, .kong)
        XCTAssertEqual(TableImpact(meld: .addedKong).sound, .kong)
    }

    func testMaterialPairingsHaveArtworkAndFeedback() throws {
        let boards = BoardStyle.allCases.filter { $0 != .automatic }
        let tiles = TileMaterialStyle.allCases.filter { $0 != .automatic }
        XCTAssertEqual(boards.count, 5)
        XCTAssertEqual(tiles.count, 9)
        XCTAssertEqual(BoardStyle.automatic.resolved(for: .light), .snowWhite)
        XCTAssertEqual(BoardStyle.automatic.resolved(for: .dark), .jadeWalnut)
        XCTAssertEqual(TileMaterialStyle.automatic.resolved(for: .light), .porcelain)
        XCTAssertEqual(TileMaterialStyle.automatic.resolved(for: .dark), .classic)
        XCTAssertEqual(TileMaterialStyle(storedValue: "modern"), .porcelain)
        XCTAssertEqual(TileMaterialStyle.redwood.material, .ivoryRedwood)

        let audio = TableAudio()
        let classic = TableFeedbackProfile(tile: .classic, surface: .wool)
        let win = try XCTUnwrap(audio.recording(for: .win, profile: classic))
        let materialCues: [TableAudio.Cue] = [.discard, .shuffle, .meld, .kong]
        var materialSounds: [TableAudio.Cue: Set<Data>] = [:]

        for board in boards {
            XCTAssertNotNil(UIImage(named: board.railArtwork), board.rawValue)
            XCTAssertNotNil(UIImage(named: board.surface.artwork), board.rawValue)
            for tile in tiles {
                XCTAssertEqual(TileMaterialStyle(storedValue: tile.rawValue), tile)
                XCTAssertEqual(board.resolved(for: .light), board)
                XCTAssertEqual(tile.resolved(for: .dark), tile)
                XCTAssertNotNil(UIImage(named: tile.backArtwork), tile.rawValue)
                XCTAssertNotNil(UIImage(named: tile.frontArtwork), tile.rawValue)

                let profile = TableFeedbackProfile(tile: tile.material, surface: board.surface)
                for cue in TableAudio.Cue.allCases {
                    let sample = try XCTUnwrap(audio.recording(for: cue, profile: profile))
                    let player = try AVAudioPlayer(data: sample)
                    XCTAssertGreaterThan(player.duration, 0)
                    if materialCues.contains(cue) {
                        let folder = "MaterialSounds/\(tile.material.rawValue)/\(board.surface.rawValue)"
                        let file = try XCTUnwrap(Bundle.main.url(forResource: cue.rawValue, withExtension: "wav",
                                                                 subdirectory: folder), folder)
                        XCTAssertEqual(sample, try Data(contentsOf: file), "\(folder)/\(cue.rawValue)")
                        materialSounds[cue, default: []].insert(sample)
                    }
                    if cue == .win { XCTAssertEqual(sample, win) }
                }
            }
        }

        for cue in materialCues {
            XCTAssertEqual(materialSounds[cue]?.count, 15, cue.rawValue)
        }
    }

    func testEachTileFaceStyleProvidesEveryMarking() throws {
        let kinds = Set(Tile.fullSet.map(\.kind))
        XCTAssertEqual(kinds.count, 42)
        for style in TileFaceStyle.allCases {
            for kind in kinds {
                let marking = try XCTUnwrap(TileMarkings.image(for: kind, style: style)?.cgImage,
                                            "\(style.rawValue): \(kind.spokenName)")
                XCTAssertEqual(marking.width, 192)
                XCTAssertEqual(marking.height, 268)
            }
        }
    }

    func testOneCircleMarkingsStayRound() throws {
        for style in TileFaceStyle.allCases {
            let context = try markingBitmap(for: TileKind(.circles, 1), style: style)
            let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
            var bounds = CGRect.null
            for y in 0..<context.height {
                for x in 0..<context.width where pixels[(y * context.width + x) * 4 + 3] > 180 {
                    bounds = bounds.union(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
            XCTAssertFalse(bounds.isNull, style.rawValue)
            XCTAssertEqual(bounds.width, bounds.height, accuracy: 4, style.rawValue)
        }
    }

    func testGoldOutlineAndCornerKeepCirclePipsUncovered() throws {
        for style in TileFaceStyle.allCases {
            for width: CGFloat in [30, 35, 43, 53] {
                for rank in 8...9 {
                    let kind = TileKind(.circles, rank)
                    for selected in [false, true] {
                        let ordinary = try upperPipInkCount(kind, style: style, width: width, selected: selected)
                        let gold = try upperPipInkCount(kind, style: style, width: width, gold: true, selected: selected)
                        let sample = "\(style.rawValue) \(kind.spokenName) at \(width) pt, selected \(selected)"
                        XCTAssertGreaterThan(ordinary, 32, sample)
                        // Allow small changes in the number of antialiased pixels.
                        XCTAssertGreaterThanOrEqual(gold, ordinary - ordinary / 20, sample)
                    }
                }
            }
        }
    }

    func testCharacterNumeralPlacement() throws {
        // These three faces put a blue Chinese numeral above the red wan.
        for style in [TileFaceStyle.photoMatched, .minimal, .traditional] {
            var numeralCenters: [Double] = []
            var numeralWidths: [Int] = []
            for rank in 1...9 {
                let context = try markingBitmap(for: TileKind(.characters, rank), style: style)
                let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
                let width = context.width
                var numeralTop: Int?
                var numeralBottom: Int?
                var numeralLeft = width
                var numeralRight = -1
                var wanTop: Int?
                for index in 0..<(width * context.height) {
                    let pixel = pixels.advanced(by: index * 4)
                    guard pixel[3] > 80 else { continue }
                    let red = Int(pixel[0]), green = Int(pixel[1]), blue = Int(pixel[2])
                    if blue > max(red, green) + 15 {
                        let row = index / width
                        let column = index % width
                        if numeralTop == nil { numeralTop = row }
                        numeralBottom = row
                        numeralLeft = min(numeralLeft, column)
                        numeralRight = max(numeralRight, column)
                    }
                    if red > max(blue, green) + 15 && wanTop == nil { wanTop = index / width }
                }
                let face = "\(style.rawValue) rank \(rank)"
                let top = try XCTUnwrap(numeralTop, face)
                let bottom = try XCTUnwrap(numeralBottom, face)
                let gap = try XCTUnwrap(wanTop, face) - bottom - 1
                XCTAssertGreaterThanOrEqual(gap, 11, face)
                numeralCenters.append(Double(top + bottom) / 2)
                numeralWidths.append(numeralRight - numeralLeft + 1)
            }
            XCTAssertEqual(numeralCenters[0], numeralCenters[2], accuracy: 6, style.rawValue)
            XCTAssertLessThanOrEqual(numeralWidths[3], max(numeralWidths[4], numeralWidths[8]), style.rawValue)
        }
    }

    func testLowerRedPipRowsStaySeparate() throws {
        let samples: [(TileFaceStyle, Int)] = [(.photoMatched, 6), (.photoMatched, 7),
                                              (.traditional, 6), (.traditional, 7)]
        for (style, rank) in samples {
            let context = try markingBitmap(for: TileKind(.circles, rank), style: style)
            let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
            let redRows = (0..<context.height).filter { row in
                (0..<context.width).contains { column in
                    let pixel = pixels.advanced(by: row * context.bytesPerRow + column * 4)
                    return pixel[3] >= 128 && Int(pixel[0]) > max(Int(pixel[1]), Int(pixel[2])) + 15
                }
            }
            let gaps = zip(redRows, redRows.dropFirst()).map { $1 - $0 - 1 }.filter { $0 > 0 }
            let face = "\(style.rawValue) rank \(rank)"
            XCTAssertEqual(gaps.count, 1, face)
            XCTAssertGreaterThanOrEqual(gaps.first ?? 0, 3, face)
        }
    }

    func testCompactTraditionalCirclesAndWhiteDragonHaveDistinctMarkings() throws {
        let kinds = (1...9).map { TileKind(.circles, $0) } + [TileKind(.dragon, 3)]
        for kind in kinds {
            let regular = try XCTUnwrap(TileMarkings.image(for: kind, style: .traditional))
            let compact = try XCTUnwrap(TileMarkings.image(for: kind, style: .traditional, compact: true))
            XCTAssertEqual(compact.cgImage?.width, 192, kind.spokenName)
            XCTAssertEqual(compact.cgImage?.height, 268, kind.spokenName)
            XCTAssertNotEqual(try XCTUnwrap(regular.pngData()), try XCTUnwrap(compact.pngData()), kind.spokenName)
        }
    }

    func testNumbersAndSymbolsHasDistinctInkForEveryFaceAndCompactWind() throws {
        let kinds = Set(Tile.fullSet.map(\.kind))
        for lightInk in [false, true] {
            var seen: Set<Data> = []
            for kind in kinds {
                let image = try XCTUnwrap(TileMarkings.image(for: kind, style: .numbersAndSymbols,
                                                             lightInk: lightInk))
                let full = try XCTUnwrap(image.pngData())
                XCTAssertTrue(seen.insert(full).inserted, "Duplicate face: \(kind.spokenName)")
                let context = try bitmap(for: XCTUnwrap(image.cgImage))
                let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
                let ink = stride(from: 3, to: context.height * context.bytesPerRow, by: 4).count { pixels[$0] > 200 }
                XCTAssertGreaterThan(ink, 100, kind.spokenName)
                XCTAssertLessThan(ink, context.width * context.height / 2, kind.spokenName)

                let compact = try XCTUnwrap(TileMarkings.image(for: kind, style: .numbersAndSymbols,
                                                               compact: true, lightInk: lightInk)?.pngData())
                if kind.suit == .wind {
                    XCTAssertTrue(seen.insert(compact).inserted, "Duplicate compact wind: \(kind.spokenName)")
                } else {
                    XCTAssertTrue(full == compact, kind.spokenName)
                }
                if lightInk {
                    let dark = try XCTUnwrap(TileMarkings.image(for: kind, style: .numbersAndSymbols)?.pngData())
                    XCTAssertFalse(dark == full, "Dark material needs its own ink: \(kind.spokenName)")
                }
            }
            XCTAssertEqual(seen.count, 46)
        }
    }

    func testNumbersAndSymbolsSevenAndEightBambooKeepSeparatedGroupsAndMultipleInks() throws {
        for lightInk in [false, true] {
            for rank in [7, 8] {
                let image = try XCTUnwrap(TileMarkings.image(for: TileKind(.bamboo, rank), style: .numbersAndSymbols,
                                                             lightInk: lightInk)?.cgImage)
                let context = try bitmap(for: image)
                let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
                var bounds = CGRect.null
                var greenInk = 0
                var accentInk = 0
                var inkInsideGap = 0
                let center = image.height / 2
                for y in 0..<image.height {
                    for x in 0..<image.width {
                        let pixel = pixels.advanced(by: y * context.bytesPerRow + x * 4)
                        guard pixel[3] > 180 else { continue }
                        bounds = bounds.union(CGRect(x: x, y: y, width: 1, height: 1))
                        if abs(y - center) < 7 { inkInsideGap += 1 }
                        let r = Int(pixel[0]), g = Int(pixel[1]), b = Int(pixel[2])
                        if g > max(r, b) + 20 { greenInk += 1 }
                        let accentContrast = rank == 7 ? r - max(g, b) : b - max(r, g)
                        if accentContrast > 20 { accentInk += 1 }
                    }
                }
                XCTAssertEqual(inkInsideGap, 0, "Bamboo \(rank) groups overlap")
                XCTAssertGreaterThan(greenInk, 400, "Missing green stems on bamboo \(rank)")
                XCTAssertGreaterThan(accentInk, 400, "Missing colored stems on bamboo \(rank)")
                if rank == 8 {
                    // Eight should fill a similar area to the surrounding high bamboo ranks.
                    XCTAssertTrue((0.53...0.66).contains(bounds.width / CGFloat(image.width)))
                    XCTAssertTrue((0.57...0.7).contains(bounds.height / CGFloat(image.height)))
                }
            }
        }
    }

    func testNumbersAndSymbolsKeepsGoldAndSelectionVisibleWithoutCornerLabels() throws {
        for material in [TileMaterialStyle.porcelain, .blackLacquer] {
            for width: CGFloat in [17, 30, 48] {
                func render(gold: Bool, selected: Bool, labels: Bool = false,
                            style: TileFaceStyle = .numbersAndSymbols) throws -> CGImage {
                    let renderer = ImageRenderer(content:
                        TileFace(kind: TileKind(.wind, 3), gold: gold, selected: selected)
                            .frame(width: width, height: width / TileFace.artworkAspectRatio)
                            .environment(\.tileFaceStyle, style)
                            .environment(\.tileMaterial, material)
                            .environment(\.showsTileLabels, labels)
                            .padding(5)
                            .background(Color.gray)
                    )
                    renderer.scale = 3
                    return try XCTUnwrap(renderer.cgImage)
                }
                let scaleWidth = width * 3
                let labelArea = CGRect(x: 17, y: 17, width: scaleWidth / 2,
                                       height: min(42, scaleWidth / 2)).integral
                let corner = CGRect(x: 15 + 0.75 * scaleWidth, y: 15 + 0.04 * scaleWidth,
                                    width: scaleWidth * 0.2, height: scaleWidth * 0.2).integral
                let outerEdge = CGRect(x: 13, y: 15 + scaleWidth / 2, width: 2, height: scaleWidth / 3).integral
                // A real west-wind label must register even in the smallest sample.
                let classic = try render(gold: false, selected: false, style: .photoMatched)
                let classicLabeled = try render(gold: false, selected: false, labels: true, style: .photoMatched)
                XCTAssertGreaterThan(try changedPixelCount(classic, classicLabeled, crop: labelArea), 24,
                                     "Label control at \(width) pt on \(material.rawValue)")
                for selected in [false, true] {
                    let ordinary = try render(gold: false, selected: selected)
                    let gold = try render(gold: true, selected: selected)
                    let labeled = try render(gold: true, selected: selected, labels: true)
                    XCTAssertLessThanOrEqual(try changedPixelCount(gold, labeled, crop: labelArea), 4,
                                             "Unexpected label at \(width) pt on \(material.rawValue)")
                    XCTAssertGreaterThan(try changedPixelCount(ordinary, gold, crop: corner), 12,
                                         "Missing gold cap at \(width) pt on \(material.rawValue)")
                    let edge = try renderedPixels(gold, crop: outerEdge)
                    let teal = stride(from: 0, to: edge.count, by: 4).count { index in
                        let red = Int(edge[index]), green = Int(edge[index + 1]), blue = Int(edge[index + 2])
                        return green > red + 40 && abs(blue - green) < 25
                    }
                    XCTAssertEqual(teal > 0, selected, "Outer selection at \(width) pt on \(material.rawValue)")
                }
            }
        }
    }

    private func changedPixelCount(_ first: CGImage, _ second: CGImage, crop: CGRect) throws -> Int {
        let lhs = try renderedPixels(first, crop: crop)
        let rhs = try renderedPixels(second, crop: crop)
        // Ignore small gradient and antialiasing differences between independent renders.
        return stride(from: 0, to: lhs.count, by: 4).count { index in
            (0..<3).contains { channel in
                abs(Int(lhs[index + channel]) - Int(rhs[index + channel])) > 24
            }
        }
    }

    private func renderedPixels(_ image: CGImage, crop: CGRect) throws -> Data {
        let context = try bitmap(for: XCTUnwrap(image.cropping(to: crop)))
        return Data(bytes: try XCTUnwrap(context.data), count: context.bytesPerRow * context.height)
    }

    private func markingBitmap(for kind: TileKind, style: TileFaceStyle) throws -> CGContext {
        try bitmap(for: XCTUnwrap(TileMarkings.image(for: kind, style: style)?.cgImage))
    }

    private func upperPipInkCount(_ kind: TileKind, style: TileFaceStyle, width: CGFloat,
                                  gold: Bool = false, selected: Bool = false) throws -> Int {
        let renderer = ImageRenderer(content:
            TileFace(kind: kind, gold: gold, selected: selected, showsGoldBadge: false)
                .frame(width: width, height: width / TileFace.artworkAspectRatio)
                .environment(\.tileMaterial, .porcelain)
                .environment(\.tileFaceStyle, style)
        )
        renderer.scale = 3
        let image = try XCTUnwrap(renderer.cgImage)
        // Sample the row closest to the gold marker, away from the outlines.
        let side = ceil(CGFloat(image.width) * 0.13)
        let top = ceil(CGFloat(image.width) * 0.20)
        let crop = CGRect(x: side, y: top, width: CGFloat(image.width) - 2 * side,
                          height: ceil(CGFloat(image.width) * 0.32))
        let context = try bitmap(for: XCTUnwrap(image.cropping(to: crop)))
        let pixels = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        return stride(from: 0, to: context.bytesPerRow * context.height, by: 4).count { index in
            let red = Int(pixels[index])
            let green = Int(pixels[index + 1])
            let blue = Int(pixels[index + 2])
            let contrast = kind.rank == 8 ? blue - max(red, green) : green - max(red, blue)
            return contrast > 24
        }
    }

    private func bitmap(for image: CGImage) throws -> CGContext {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context
    }
}
