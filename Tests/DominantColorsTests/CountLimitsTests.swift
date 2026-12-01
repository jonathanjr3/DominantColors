//
//  CountLimitsTests.swift
//

import XCTest
@testable import DominantColors

final class CountLimitsTests: XCTestCase {
    private func makeImage(width: Int) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
            space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: 20))
        return try XCTUnwrap(context.makeImage())
    }

    func testNoDominantColorsWithoutAPositiveCount() throws {
        let image = try makeImage(width: 100)
        for count in [0, -1] {
            XCTAssertTrue(try DominantColors.dominantColors(image: image, maxCount: count).isEmpty)
        }
        XCTAssertEqual(try DominantColors.dominantColors(image: image, maxCount: 1).count, 1)
    }

    func testMoreAverageColorsThanFitInAByte() throws {
        XCTAssertEqual(try DominantColors.averageColors(image: makeImage(width: 300), count: 256).count, 256)
    }

    func testAverageColorsRejectsCountsOutOfRange() throws {
        let image = try makeImage(width: 100)
        for count in [-1, 0, 101] {
            XCTAssertThrowsError(try DominantColors.averageColors(image: image, count: count))
        }
    }
}
