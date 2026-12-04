//
//  PixelCountTests.swift
//
//
//  Created by Jonathan Rajya on 26.10.2026.
//

import Testing
@preconcurrency import CoreGraphics
@testable import DominantColors

struct PixelCountTests {

    /// Four almost identical reds, filed under different shades so that they only meet when the shades are combined.
    private func similarRedsByShade() -> [ColorShade: [ColorFrequency]] {
        [
            .red: [ColorFrequency(color: srgb(1, 0, 0), count: 40)],
            .redOrange: [ColorFrequency(color: srgb(0.99, 0, 0), count: 30)],
            .dark: [ColorFrequency(color: srgb(0.98, 0, 0), count: 20)],
            .bright: [ColorFrequency(color: srgb(0.97, 0, 0), count: 10)],
        ]
    }

    @Test func combiningShadesKeepsEveryPixel() {
        let colors = DominantColors.combineShades(similarRedsByShade(), maxCount: 3, formula: .CIE94, deltaColors: 10)

        #expect(colors.count == 1)
        #expect(colors.map(\.frequency).reduce(0, +) == 100)
    }

    /// Four reds about 5.5 apart (CIE94): with a delta of 2 nothing merges until the delta has grown past them,
    /// and then neighbors merge in pairs, leaving fewer colors than asked for.
    private func spacedRedsByShade() -> [ColorShade: [ColorFrequency]] {
        [
            .red: [ColorFrequency(color: srgb(1, 0, 0), count: 40)],
            .redOrange: [ColorFrequency(color: srgb(0.9, 0, 0), count: 30)],
            .dark: [ColorFrequency(color: srgb(0.8, 0, 0), count: 20)],
            .bright: [ColorFrequency(color: srgb(0.7, 0, 0), count: 10)],
        ]
    }

    /// Colors brought back after combining went too far must not also stay counted in the color they were merged into.
    @Test func colorsBroughtBackAreNotCountedTwice() {
        let colorsByShade = spacedRedsByShade()
        var colors = DominantColors.combineShades(colorsByShade, maxCount: 3, formula: .CIE94, deltaColors: 2)
        #expect(colors.count < 3)

        let additionalColors = DominantColors.getAdditionalColors(count: 3 - colors.count, current: colors, from: colorsByShade, formula: .CIE94, deltaColors: 2)
        colors += additionalColors

        #expect(!additionalColors.isEmpty)
        #expect(colors.count == 3)
        #expect(colors.map(\.frequency).reduce(0, +) == 100)
    }

    /// Colors closer than `deltaColors` to one already in the palette are not brought back.
    @Test func nearDuplicatesAreNotBroughtBack() {
        let colorsByShade = similarRedsByShade()
        let colors = DominantColors.combineShades(colorsByShade, maxCount: 3, formula: .CIE94, deltaColors: 10)

        let additionalColors = DominantColors.getAdditionalColors(count: 3 - colors.count, current: colors, from: colorsByShade, formula: .CIE94, deltaColors: 10)

        #expect(additionalColors.isEmpty)
        #expect(colors.map(\.frequency) == [100])
    }

    /// When a merged color was itself merged into another one, its pixels come out of both.
    @Test(arguments: [[0, 1], [1, 0]])
    func bringingBackAChainOfMergedColors(order: [Int]) {
        // `inner` was merged into `middle`, then `middle` into `outer`.
        let inner = ColorFrequency(color: srgb(1, 0, 0), count: 1)
        let middle = ColorFrequency(color: srgb(0, 1, 0), count: 2 + 1)
        let outer = ColorFrequency(color: srgb(0, 0, 1), count: 4 + 2 + 1)
        inner.mergedInto = middle
        middle.mergedInto = outer
        let candidates = [inner, middle]

        var additionalColors = [ColorFrequency]()
        for index in order {
            additionalColors += DominantColors.getAdditionalColors(
                count: 1,
                current: [outer] + additionalColors,
                from: [.red: [candidates[index]]],
                formula: .CIE94,
                deltaColors: 10
            )
        }

        #expect(additionalColors.count == 2)
        #expect(inner.frequency == 1)
        #expect(middle.frequency == 2)
        #expect(outer.frequency == 4)
        #expect(inner.mergedInto == nil)
        #expect(middle.mergedInto == nil)
    }

    /// Neighbouring 0...255 values can round to the same `CGColor`: they must become one color with all their pixels.
    @Test func valuesRoundingToTheSameColorAreAddedTogether() throws {
        let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let counts = [RGB255(red: 199, green: 0, blue: 0): 3, RGB255(red: 200, green: 0, blue: 0): 5]
        #expect(RGB255(red: 199, green: 0, blue: 0).cgColor(colorSpace: colorSpace) == RGB255(red: 200, green: 0, blue: 0).cgColor(colorSpace: colorSpace))

        let colors = DominantColors.filterColorsByShade(counts, colorSpace: colorSpace, flags: []).values.flatMap { $0 }

        #expect(colors.count == 1)
        #expect(colors.first?.frequency == 8)
    }

    @Test func minCountAppliesToEachValueBeforeAddingThemTogether() throws {
        let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let counts = [RGB255(red: 199, green: 0, blue: 0): 3, RGB255(red: 200, green: 0, blue: 0): 5]

        let colors = DominantColors.filterColorsByShade(counts, colorSpace: colorSpace, minCount: 4, flags: []).values.flatMap { $0 }

        #expect(colors.map(\.frequency) == [5])
    }
}

struct ColorFrequencyCacheTests {

    @Test func changingColorUpdatesShade() {
        let colorFrequency = ColorFrequency(color: srgb(1, 0, 0), count: 1)
        #expect(colorFrequency.shade == .red)

        colorFrequency.color = srgb(0, 0, 0)

        #expect(colorFrequency.shade == .black)
    }

    @Test func shadeMatchesTheColor() {
        for red in stride(from: 0, through: 255, by: 15) {
            for blue in stride(from: 0, through: 255, by: 15) {
                let color = srgb(CGFloat(red) / 255, 0.4, CGFloat(blue) / 255)
                let colorFrequency = ColorFrequency(color: color, count: 3)

                #expect(colorFrequency.shade == ColorShade(cgColor: color))
            }
        }
    }

    /// Two objects with the same color and value must still sort the same way whatever order they come in.
    @Test func tiesOnColorAreBrokenByFrequency() {
        let red = srgb(1, 0, 0)
        let few = ColorFrequency(color: red, count: 1)
        let many = ColorFrequency(color: red, count: 2)

        let forward = [few, many].sortedDescending(by: { $0.color.relativeLuminance })
        let backward = [many, few].sortedDescending(by: { $0.color.relativeLuminance })

        #expect(forward.map(\.frequency) == [1, 2])
        #expect(backward.map(\.frequency) == [1, 2])
    }
}

struct DifferenceTests {

    @Test func euclideanDoesNotConvertToLab() {
        let red = srgb(1, 0, 0)
        let blue = srgb(0, 0, 1)
        var converted = false
        func lab(_ color: CGColor) -> Lab {
            converted = true
            return Lab(color)
        }

        let difference = red.difference(from: blue, using: .euclidean, lab: lab(red), otherLab: lab(blue))

        #expect(!converted)
        #expect(difference == red.difference(from: blue, using: .euclidean))
    }
}

struct RGB255Tests {

    @Test func colorsAreOpaque() throws {
        let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))

        let color = RGB255(red: 10, green: 20, blue: 30).cgColor(colorSpace: colorSpace)

        #expect(color.alpha == 1)
        #expect(color.components?.last == 1)
    }

    /// Values share a `cgColorKey` exactly when they make the same color, which is what merging them relies on.
    @Test(arguments: [CGColorSpace.sRGB, CGColorSpace.linearSRGB])
    func cgColorKeyMatchesTheColorMade(colorSpaceName: CFString) throws {
        let colorSpace = try #require(CGColorSpace(name: colorSpaceName))
        let rounding = ChannelRounding(colorSpace: colorSpace)
        let reds = (0...255).map { RGB255(red: UInt8($0), green: 0, blue: 0) }
        let colors = reds.map { $0.cgColor(colorSpace: colorSpace, rounding: rounding) }

        for (index, red) in reds.enumerated() {
            for (otherIndex, other) in reds.enumerated() where abs(index - otherIndex) <= 3 {
                #expect((red.cgColorKey(rounding: rounding) == other.cgColorKey(rounding: rounding)) == (colors[index] == colors[otherIndex]))
            }
        }
    }

    /// In a linear color space the darkest values are each more than a hundredth apart to the eye,
    /// up to 17 of 255, so none of them may round together.
    @Test func linearRoundingKeepsDarkValuesApart() {
        let steps = (0...17).map { ChannelRounding.linear.step(UInt8($0)) }
        #expect(Set(steps).count == steps.count)
    }

    @Test(arguments: [
        (CGColorSpace.sRGB, false), (CGColorSpace.displayP3, false), (CGColorSpace.adobeRGB1998, false),
        (CGColorSpace.itur_2100_PQ, false), (CGColorSpace.genericGrayGamma2_2, false),
        (CGColorSpace.linearSRGB, true), (CGColorSpace.extendedLinearDisplayP3, true), (CGColorSpace.linearITUR_2020, true),
        (CGColorSpace.genericRGBLinear, true), (CGColorSpace.linearGray, true),
    ])
    func findsLinearColorSpaces(colorSpaceName: CFString, isLinear: Bool) throws {
        let colorSpace = try #require(CGColorSpace(name: colorSpaceName))
        let rounding = ChannelRounding(colorSpace: colorSpace)
        let expected: ChannelRounding = isLinear ? .linear : .gammaEncoded
        #expect((0...255).allSatisfy { rounding.step(UInt8($0)) == expected.step(UInt8($0)) })
    }
}

struct ColorCountingTests {

    /// A 64 x 48 image where nearly every pixel has its own color, with a transparent band at the top,
    /// and its pixels as 8-bit RGBA, row by row.
    private func manyColorsImage() throws -> (image: CGImage, pixels: [UInt8]) {
        let (width, height) = (64, 48)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for y in 8..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4
                (pixels[i], pixels[i + 1], pixels[i + 2], pixels[i + 3]) = (UInt8(x * 4), UInt8(y * 5), UInt8((x * 7 + y * 3) % 256), 255)
            }
        }
        let image = try makeImage(width: width, height: height) { context in
            let data = context.data!.assumingMemoryBound(to: UInt8.self)
            for y in 0..<height {
                for byte in 0..<(width * 4) {
                    data[y * context.bytesPerRow + byte] = pixels[y * width * 4 + byte]
                }
            }
        }
        return (image, pixels)
    }

    /// Counts the opaque-enough pixels `step` apart directly, the way the library is meant to.
    private func expectedCounts(_ pixels: [UInt8], width: Int, height: Int, step: Int, inset: Int) -> [RGB255: Int] {
        var counts = [RGB255: Int]()
        for y in stride(from: inset, to: height / step * step, by: step) {
            for x in stride(from: inset, to: width / step * step, by: step) {
                let i = (y * width + x) * 4
                guard pixels[i + 3] > 150 else { continue }
                counts[RGB255(red: pixels[i], green: pixels[i + 1], blue: pixels[i + 2]), default: 0] += 1
            }
        }
        return counts
    }

    @Test func countsEveryPixelOfEveryColor() throws {
        let (image, pixels) = try manyColorsImage()

        let counts = try DominantColors.extractColors(image)

        #expect(counts == expectedCounts(pixels, width: image.width, height: image.height, step: 1, inset: 0))
        #expect(counts.values.reduce(0, +) == 64 * 40)
    }

    @Test func countsTheSampledPixelsOfAPixellatedImage() throws {
        let (image, pixels) = try manyColorsImage()

        let counts = try DominantColors.extractColors(pixellate: image, pixelSize: 4)

        #expect(counts == expectedCounts(pixels, width: image.width, height: image.height, step: 4, inset: 2))
    }
}
