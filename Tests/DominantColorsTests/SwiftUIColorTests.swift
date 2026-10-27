//
//  SwiftUIColorTests.swift
//
//
//  Created by Jonathan Rajya on 18.10.2026.
//

import SwiftUI
import Testing
@testable import DominantColors

struct SwiftUIColorTests {

    /// A 40x40 image, half red and half blue.
    private func makeHalfRedHalfBlueImage() throws -> CGImage {
        try makeImage(width: 40, height: 40) {
            $0.setFillColor(srgb(1, 0, 0))
            $0.fill(CGRect(x: 0, y: 0, width: 20, height: 40))
            $0.setFillColor(srgb(0, 0, 1))
            $0.fill(CGRect(x: 20, y: 0, width: 20, height: 40))
        }
    }

    @Test func swiftUIColorsMatchCGColors() throws {
        let image = try makeHalfRedHalfBlueImage()

        let cgColors = try DominantColors.dominantColors(image: image, quality: .best, maxCount: 2)
        let colors = try DominantColors.dominantSwiftUIColors(image: image, quality: .best, maxCount: 2)

        #expect(colors.count == cgColors.count)
        #expect(colors.count == 2)
    }
}
