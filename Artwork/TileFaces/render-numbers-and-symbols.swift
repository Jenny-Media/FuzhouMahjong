import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Run from the repository root: swift Artwork/TileFaces/render-numbers-and-symbols.swift
// The approved ZIP is the design master. Only the engraved marks and the gold fitting
// are baked here; the game supplies its chosen material and selection outline.
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let catalog = root.appendingPathComponent("App/Assets.xcassets/TileMarkings")
let archive = root.appendingPathComponent("Artwork/TileFaces/numbers-and-symbols.zip")
let unpacked = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let cellWidth = 192
let cellHeight = 268
let namespace = "http://www.w3.org/2000/svg"

let winds = ["east", "south", "west", "north"].map { "wind-" + $0 }
let faces = ["characters", "circles", "bamboo"].flatMap { suit in
    (1...9).map { "\(suit)-\($0)" }
} + winds + ["dragon-red", "dragon-green", "dragon-white", "flower-plum",
             "flower-orchid", "flower-chrysanthemum", "flower-bamboo",
             "season-spring", "season-summer", "season-autumn", "season-winter"]

enum ArtworkError: Error { case invalidSVG(URL), cannotWrite(URL), cannotUnpack }

func engraving(at url: URL, isOverlay: Bool) throws -> NSImage {
    let document = try XMLDocument(contentsOf: url)
    guard let svg = document.rootElement(),
          let layer = svg.elements(forLocalName: "g", uri: namespace).first else {
        throw ArtworkError.invalidSVG(url)
    }

    if !isOverlay {
        // In the master these three rectangles are the material, its sidewall and its rim.
        let substrate = Array((layer.children ?? []).compactMap { $0 as? XMLElement }.prefix(3))
        guard substrate.count == 3, substrate.allSatisfy({ $0.localName == "rect" }),
              substrate[1].attribute(forName: "fill")?.stringValue == "url(#porcelain)" else {
            throw ArtworkError.invalidSVG(url)
        }
        substrate.forEach { $0.detach() }
    }
    // Keep the engraved shapes isotropic. Fit the gold perimeter to the full playable
    // face, with a small allowance at the top for the master SVG's centered stroke.
    let viewport = isOverlay ? "0 -0.7 100 130.7" : "0 0 100 132"
    let aspect = isOverlay ? "none" : "xMidYMid meet"
    let drawing = """
        <svg xmlns="\(namespace)" width="\(cellWidth)" height="\(cellHeight)"
             viewBox="\(viewport)" preserveAspectRatio="\(aspect)">\(layer.xmlString)</svg>
        """
    guard let image = NSImage(data: Data(drawing.utf8)) else { throw ArtworkError.invalidSVG(url) }
    return image
}

func writeAtlas(named name: String, sources: [URL], columns: Int, isOverlay: Bool = false) throws {
    precondition(sources.count.isMultiple(of: columns))
    let rows = sources.count / columns
    let width = cellWidth * columns
    let height = cellHeight * rows
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                            bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    for (index, url) in sources.enumerated() {
        let x = (index % columns) * cellWidth
        let y = (rows - 1 - index / columns) * cellHeight
        let image = try engraving(at: url, isOverlay: isOverlay)
        image.draw(in: CGRect(x: x, y: y, width: cellWidth, height: cellHeight),
                   from: .zero, operation: .sourceOver, fraction: 1)
    }
    let directory = catalog.appendingPathComponent(name + ".imageset")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let file = directory.appendingPathComponent("markings.png")
    guard let output = CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil),
          let image = context.makeImage() else { throw ArtworkError.cannotWrite(file) }
    CGImageDestinationAddImage(output, image, nil)
    guard CGImageDestinationFinalize(output) else { throw ArtworkError.cannotWrite(file) }
    let metadata = #"{"images":[{"filename":"markings.png","idiom":"universal","scale":"1x"}],"info":{"author":"xcode","version":1}}"#
    try (metadata + "\n").write(to: directory.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
}

try FileManager.default.createDirectory(at: unpacked, withIntermediateDirectories: false)
defer { try? FileManager.default.removeItem(at: unpacked) }
let unzip = Process()
unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
unzip.arguments = ["-x", "-k", archive.path, unpacked.path]
try unzip.run()
unzip.waitUntilExit()
guard unzip.terminationStatus == 0 else { throw ArtworkError.cannotUnpack }

for (theme, prefix) in [("ivory", "NumbersSymbols"), ("lacquer", "NumbersSymbolsLightInk")] {
    let source = unpacked.appendingPathComponent(theme)
    try writeAtlas(named: prefix + "Markings", sources: faces.map {
        source.appendingPathComponent("faces/\($0).svg")
    }, columns: 7)
    try writeAtlas(named: prefix + "CompactWinds", sources: winds.map {
        source.appendingPathComponent("compact-winds/\($0).svg")
    }, columns: 4)
    try writeAtlas(named: prefix + "Gold", sources: [source.appendingPathComponent("overlays/gold.svg")],
                   columns: 1, isOverlay: true)
}
