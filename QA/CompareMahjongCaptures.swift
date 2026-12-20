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

private func captures(in paths: ArraySlice<String>) throws -> [String: URL] {
    var result: [String: URL] = [:]
    for path in paths {
        let directory = URL(fileURLWithPath: path)
        let manifest = try Data(contentsOf: directory.appendingPathComponent("manifest.json"))
        for test in try JSONDecoder().decode([Test].self, from: manifest) {
            for item in test.attachments where item.exportedFileName.hasSuffix(".png") {
                // Strip the per-run index and attachment UUID that XCTest appends.
                let name = item.suggestedHumanReadableName.replacingOccurrences(
                    of: "_[0-9]+_[0-9a-fA-F-]+[.]png$", with: "", options: .regularExpression)
                let key = [item.deviceId, test.testIdentifier, name].joined(separator: "/")
                guard result[key] == nil else { throw Failure("Duplicate capture \(key)") }
                result[key] = directory.appendingPathComponent(item.exportedFileName)
            }
        }
    }
    guard !result.isEmpty else { throw Failure("No named PNG attachments") }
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
        var count = 0, left = a.width, top = a.height, right = 0, bottom = 0
        for index in a.data.indices where a.data[index] != b.data[index] {
            let x = index % a.width, y = index / a.width
            count += 1
            left = min(left, x)
            right = max(right, x)
            top = min(top, y)
            bottom = max(bottom, y)
        }
        let name = key.split(separator: "/").last ?? ""
        if count > 0 {
            differences += 1
            print(name, count, "changed pixels x=\(left)...\(right) y=\(top)...\(bottom)", first.path, second.path)
        } else {
            print(name, "identical")
        }
    }
    print("\(original.count) baseline captures, \(candidate.count) candidate captures, \(differences) requiring review")
    return differences
}

do {
    let args = CommandLine.arguments
    guard let split = args.firstIndex(of: "--"), split > 1, split < args.count - 1 else {
        throw Failure("Usage: swift QA/CompareMahjongCaptures.swift BASE_DIR ... -- CANDIDATE_DIR ...")
    }
    let count = try compare(captures(in: args[1..<split]), captures(in: args[(split + 1)...]))
    exit(count == 0 ? 0 : 1)
} catch {
    print(error)
    exit(2)
}
