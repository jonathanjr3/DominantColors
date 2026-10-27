//
//  DeterminismTests.swift
//
//
//  Created by Jonathan Rajya on 18.10.2026.
//

import Testing
import CoreGraphics
@testable import DominantColors

struct DeterminismTests {

    /// Colors with equal values must come out in the same order whatever order they went in,
    /// otherwise the order depends on how sets and dictionaries happened to enumerate them.
    @Test func sortingTiesDoesNotDependOnInputOrder() {
        let colors = [srgb(0, 0, 1), srgb(1, 0, 0), srgb(0, 1, 0), srgb(0.5, 0.5, 0.5)]
        let frequencies = colors.map { ColorFrequency(color: $0, count: 1) }

        let expected = frequencies.sortedDescending(by: { $0.frequency }).map(\.color)
        for permutation in [frequencies, frequencies.reversed(), Array(frequencies[2...] + frequencies[..<2])] {
            #expect(permutation.sortedDescending(by: { $0.frequency }).map(\.color) == expected)
            #expect(permutation.sortedAscending(by: { $0.frequency }).map(\.color) == expected)
        }
    }

    @Test func sortingStillOrdersByValueFirst() {
        let low = ColorFrequency(color: srgb(1, 0, 0), count: 1)
        let high = ColorFrequency(color: srgb(0, 0, 1), count: 5)

        #expect([low, high].sortedDescending(by: { $0.frequency }).map(\.frequency) == [5, 1])
        #expect([high, low].sortedAscending(by: { $0.frequency }).map(\.frequency) == [1, 5])
    }

    @Test func hashDoesNotDependOnFrequency() {
        let frequency = ColorFrequency(color: srgb(1, 0, 0), count: 1)
        let before = frequency.hashValue
        frequency.frequency = 100
        #expect(frequency.hashValue == before)
    }

    /// Three similar reds and one blue, each a quarter of the image.
    private func makeSimilarRedsImage() throws -> CGImage {
        let columns: [CGColor] = [srgb(1, 0, 0), srgb(252 / 255, 3 / 255, 0), srgb(250 / 255, 0, 3 / 255), srgb(0, 0, 1)]
        return try makeImage(width: 40, height: 40) { context in
            for (index, column) in columns.enumerated() {
                context.setFillColor(column)
                context.fill(CGRect(x: index * 10, y: 0, width: 10, height: 40))
            }
        }
    }

    /// When similar colors are merged, the merged color must count all of their pixels.
    @Test func mergedColorsKeepTheirPixelCount() throws {
        let frequencies = try DominantColors.dominantColorFrequencies(image: makeSimilarRedsImage(), quality: .best, formula: .CIE94, maxCount: 2)

        #expect(frequencies.count == 2)
        let red = try #require(frequencies.first)
        #expect(abs(red.frequency - 0.75) <= 0.02)
        #expect(abs(red.color.red - 1) <= 0.05)
    }
}
