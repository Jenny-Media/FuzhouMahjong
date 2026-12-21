// Compare named XCTest screenshots from the same simulator. See MahjongRegression.md.
import CoreGraphics
import Foundation
import ImageIO

private struct Test: Decodable {
    let testIdentifier: String
    let attachments: [Attachment]

    struct Attachment: Decodable {
        let deviceId, exportedFileName, suggestedHumanReadableName: String
    }
}

private struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

// Pin the shipping baseline separately from both exports. A skipped test or
// renamed attachment on both sides would otherwise disappear from the diff.
private let scenes: [String: Set<String>] = [
    "phone": [
        "guest-first-lobby",
        "localized-home-en", "localized-home-es", "localized-home-zh-Hans", "localized-home-zh-Hant",
        "localized-purchase-en", "localized-purchase-es", "localized-purchase-zh-Hans", "localized-purchase-zh-Hant",
        "review-discard-scorecard-en", "review-discard-scorecard-es",
        "chow-selected-456", "chow-three-choices",
        "chow-selected-456-es-symbols-lacquer", "chow-three-choices-es-symbols-lacquer"
    ],
    "duo": [
        "folded-chow-book", "folded-chow-tabletop", "duo-actions-book", "duo-actions-tabletop",
        "duo-picker-book", "duo-picker-tabletop", "duo-replacement-book", "duo-replacement-tabletop"
    ],
    "pad": ["tablet-portrait-table", "tablet-landscape-overview"]
]

private func captures(in paths: ArraySlice<String>, side: String, suites: [String: Set<String>]) throws -> [String: URL] {
    var result: [String: URL] = [:]
    var devices: [String: String] = [:]
    for path in paths {
        let directory = URL(fileURLWithPath: path)
        let manifest = try Data(contentsOf: directory.appendingPathComponent("manifest.json"))
        for test in try JSONDecoder().decode([Test].self, from: manifest) {
            for item in test.attachments where item.exportedFileName.hasSuffix(".png") {
                // Strip the per-run index and attachment UUID that XCTest appends.
                let name = item.suggestedHumanReadableName.replacingOccurrences(
                    of: "_[0-9]+_[0-9a-fA-F-]+[.]png$", with: "", options: .regularExpression)
                let key = [item.deviceId, test.testIdentifier, name].joined(separator: "/")
                guard devices[name] == nil else { throw Failure("Duplicate \(side) capture \(key)") }
                devices[name] = item.deviceId
                result[key] = directory.appendingPathComponent(item.exportedFileName)
            }
        }
    }
    var usedDevices = Set<String>()
    var unexpected = Set(devices.keys)
    for (suite, expected) in suites.sorted(by: { $0.key < $1.key }) {
        let missing = expected.subtracting(devices.keys)
        guard missing.isEmpty else {
            throw Failure("Missing \(side) \(suite) captures \(missing.sorted().joined(separator: ", "))")
        }
        let ids = Set(expected.compactMap { devices[$0] })
        guard ids.count == 1, let id = ids.first, usedDevices.insert(id).inserted else {
            throw Failure("Expected one distinct \(side) simulator for \(suite)")
        }
        unexpected.subtract(expected)
    }
    guard unexpected.isEmpty else {
        throw Failure("Unexpected \(side) captures \(unexpected.sorted().joined(separator: ", "))")
    }
    return result
}

private struct Pixels {
    let width, height: Int
    let data: [UInt32]

    init(_ url: URL) throws {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else {
            throw Failure("Cannot decode \(url.path)")
        }
        let w = image.width, h = image.height
        var buffer = [UInt32](repeating: 0, count: w * h)
        try buffer.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                          bytesPerRow: w * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                throw Failure("Cannot draw \(url.path)")
            }
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        (width, height, data) = (w, h, buffer)
    }
}

// Diagnostic only. The strict comparison below counts every pixel, including
// these regions. XCTest stores rotated iPad and Duo images in portrait order.
private func systemRegion(_ name: String, _ image: Pixels, x: Int, y: Int) -> Bool {
    switch (image.width, image.height) {
    case (1170, 2532) where scenes["phone"]!.contains(name):
        return y < 118 || y > 2490
    case (2064, 2752) where scenes["pad"]!.contains(name):
        if name == "tablet-landscape-overview" {
            return x > 2010 || ((15...25).contains(x) && (1031...1720).contains(y))
        }
        return y < 50 || ((717...1346).contains(x) && (2726...2736).contains(y))
    case (2006, 2852) where scenes["duo"]!.contains(name):
        return name.hasSuffix("-book") ? x < 235 && y < 395 : x > 1600 && y < 227
    default:
        return false
    }
}

private func compare(_ original: [String: URL], _ candidate: [String: URL]) throws -> Int {
    var differences = 0
    for key in Set(original.keys).union(candidate.keys).sorted() {
        guard let first = original[key], let second = candidate[key] else {
            print("Missing capture in \(original[key] == nil ? "baseline" : "candidate") \(key)")
            differences += 1
            continue
        }
        let a = try Pixels(first), b = try Pixels(second)
        guard a.width == b.width, a.height == b.height else {
            print("Dimensions changed \(key)")
            differences += 1
            continue
        }
        let name = key.split(separator: "/").last.map(String.init) ?? ""
        var count = 0, left = a.width, top = a.height, right = 0, bottom = 0
        var outside = 0, maxDelta = 0
        for index in a.data.indices where a.data[index] != b.data[index] {
            let x = index % a.width, y = index / a.width
            count += 1
            left = min(left, x)
            right = max(right, x)
            top = min(top, y)
            bottom = max(bottom, y)
            if !systemRegion(name, a, x: x, y: y) {
                outside += 1
                for shift in [0, 8, 16, 24] {
                    let before = Int((a.data[index] >> shift) & 255)
                    let after = Int((b.data[index] >> shift) & 255)
                    maxDelta = max(maxDelta, abs(before - after))
                }
            }
        }
        if count > 0 {
            differences += 1
            print(name, count, "changed pixels x=\(left)...\(right) y=\(top)...\(bottom)",
                  "outsideSystemRegions=\(outside) maxChannelDelta=\(maxDelta)", first.path, second.path)
        } else {
            print(name, "identical")
        }
    }
    print("\(original.count) baseline captures, \(candidate.count) candidate captures, \(differences) requiring review")
    return differences
}

do {
    var args = CommandLine.arguments.dropFirst()
    var suites = scenes
    if let option = args.first, option.hasPrefix("--") {
        suites = scenes.filter { "--" + $0.key == option }
        args.removeFirst()
    }
    guard !suites.isEmpty,
          let split = args.firstIndex(of: "--"), split > args.startIndex, split < args.endIndex - 1 else {
        throw Failure("Usage: swift QA/CompareMahjongCaptures.swift [--phone|--duo|--pad] BASE_DIR ... -- CANDIDATE_DIR ...")
    }
    let count = try compare(captures(in: args[..<split], side: "baseline", suites: suites),
                            captures(in: args[(split + 1)...], side: "candidate", suites: suites))
    exit(count == 0 ? 0 : 1)
} catch {
    print(error)
    exit(2)
}
