//
//  PixelFormatTests.swift
//
//
//  Created by Jonathan Rajya on 26.10.2026.
//

import Testing
@preconcurrency import CoreGraphics
@testable import DominantColors

struct PixelFormatTests {

    struct Format: CustomTestStringConvertible, Sendable {
        let name: String
        let bitsPerComponent: Int
        let bitmapInfo: UInt32
        let colorSpaceName: String

        var testDescription: String { name }

        static let bgra8 = Format(name: "BGRA8", bitsPerComponent: 8, bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue, colorSpaceName: CGColorSpace.sRGB as String)
        static let rgba16 = Format(name: "RGBA16", bitsPerComponent: 16, bitmapInfo: CGBitmapInfo.byteOrder16Little.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue, colorSpaceName: CGColorSpace.sRGB as String)

        static let all: [Format] = [
            Format(name: "RGBA8", bitsPerComponent: 8, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue, colorSpaceName: CGColorSpace.sRGB as String),
            bgra8,
            Format(name: "ABGR8", bitsPerComponent: 8, bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue, colorSpaceName: CGColorSpace.sRGB as String),
            Format(name: "ARGB8", bitsPerComponent: 8, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue, colorSpaceName: CGColorSpace.sRGB as String),
            Format(name: "RGBX8", bitsPerComponent: 8, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue, colorSpaceName: CGColorSpace.sRGB as String),
            Format(name: "XRGB8", bitsPerComponent: 8, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue, colorSpaceName: CGColorSpace.sRGB as String),
            rgba16,
            Format(name: "RGBA float", bitsPerComponent: 32, bitmapInfo: CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue, colorSpaceName: CGColorSpace.extendedSRGB as String),
        ]
    }

    private func image(_ format: Format, filledWith color: CGColor) throws -> CGImage {
        let colorSpace = try #require(CGColorSpace(name: format.colorSpaceName as CFString))
        return try makeImage(width: 64, height: 64, bitsPerComponent: format.bitsPerComponent, colorSpace: colorSpace, bitmapInfo: format.bitmapInfo) {
            $0.setFillColor(color)
            $0.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        }
    }

    /// Every quality must find the same color whatever the layout of the image's pixels.
    @Test(arguments: Format.all, DominantColorQuality.allCases)
    func findsTheColorInAnyPixelFormat(format: Format, quality: DominantColorQuality) throws {
        let color = srgb(0.9, 0.2, 0.1)

        let colors = try DominantColors.dominantColors(image: image(format, filledWith: color), quality: quality, maxCount: 1)

        expectRGB(try #require(colors.first?.components), 0.9, 0.2, 0.1)
    }

    @Test(arguments: [
        (CGImageAlphaInfo.none.rawValue, 8),
        (CGImageAlphaInfo.premultipliedLast.rawValue, 8),
    ])
    func findsTheGrayInDeviceGrayImages(alphaInfo: UInt32, bitsPerComponent: Int) throws {
        let image = try makeImage(width: 64, height: 64, bitsPerComponent: bitsPerComponent, colorSpace: CGColorSpaceCreateDeviceGray(), bitmapInfo: alphaInfo) {
            $0.setFillColor(gray: 0.6, alpha: 1)
            $0.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        }

        let colors = try DominantColors.dominantColors(image: image, quality: .best, maxCount: 1)

        // An opaque RGB color: in a gray color space, the components would be [gray, alpha] instead.
        let color = try #require(colors.first)
        #expect(color.alpha == 1)
        #expect(color.colorSpace?.model == .rgb)
        expectRGB(try #require(color.components), 0.6, 0.6, 0.6)
    }

    /// A linear gray image's values are linear, so they must not be taken for sRGB values.
    @Test(arguments: DominantColorQuality.allCases)
    func findsTheGrayInLinearGrayImages(quality: DominantColorQuality) throws {
        let linearGray = try #require(CGColorSpace(name: CGColorSpace.linearGray))
        let image = try makeImage(width: 64, height: 64, colorSpace: linearGray, bitmapInfo: CGImageAlphaInfo.none.rawValue) {
            $0.setFillColor(srgb(0.6, 0.6, 0.6))
            $0.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        }

        let colors = try DominantColors.dominantColors(image: image, quality: quality, maxCount: 1)

        let sRGB = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let color = try #require(colors.first?.converted(to: sRGB, intent: .defaultIntent, options: nil))
        expectRGB(try #require(color.components), 0.6, 0.6, 0.6)
    }

    /// Dark colors of a linear image must keep their value: rounded as linear values they turned black or lighter.
    @Test(arguments: [CGColorSpace.linearSRGB, CGColorSpace.linearGray], [1, 3, 8, 20, 60])
    func keepsTheDarkColorsOfLinearImages(colorSpaceName: CFString, value: Int) throws {
        let colorSpace = try #require(CGColorSpace(name: colorSpaceName))
        let isGray = colorSpace.model == .monochrome
        let image = try makeImage(width: 64, height: 64, colorSpace: colorSpace, bitmapInfo: isGray ? CGImageAlphaInfo.none.rawValue : CGImageAlphaInfo.premultipliedLast.rawValue) { context in
            // The stored value itself, so that drawing can't round it.
            let data = try! #require(context.data).assumingMemoryBound(to: UInt8.self)
            for index in 0..<(context.bytesPerRow * context.height) {
                data[index] = !isGray && index % 4 == 3 ? 255 : UInt8(value)
            }
        }

        let colors = try DominantColors.dominantColors(image: image, quality: .best, maxCount: 1)

        let sRGB = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let linearSRGB = try #require(CGColorSpace(name: CGColorSpace.linearSRGB))
        let linear = CGFloat(value) / 255
        let expected = try #require(CGColor(colorSpace: linearSRGB, components: [linear, linear, linear, 1])?.converted(to: sRGB, intent: .defaultIntent, options: nil)?.components)
        let color = try #require(colors.first?.converted(to: sRGB, intent: .defaultIntent, options: nil)?.components)
        // Within half a hundredth of sRGB's scale: the rounding, and nothing more.
        for channel in 0..<3 {
            #expect(abs(color[channel] - expected[channel]) <= 0.006, "linear \(value): \(color[channel]) against \(expected[channel])")
        }
    }

    @Test func readsTheChannelsOfBGRAInPlace() throws {
        let image = try image(Format.bgra8, filledWith: srgb(1, 0, 0))

        let layout = try #require(PixelLayout(image: image))

        #expect(layout.bytesPerPixel == 4)
        #expect([layout.blue, layout.green, layout.red, layout.alpha] == [0, 1, 2, 3])
        #expect(try ImageFilter.readablePixels(image: image) === image)
    }

    @Test func redrawsFormatsItCannotRead() throws {
        let image = try image(Format.rgba16, filledWith: srgb(1, 0, 0))
        #expect(PixelLayout(image: image) == nil)

        let redrawn = try ImageFilter.readablePixels(image: image)

        #expect(redrawn.bitsPerComponent == 8)
        #expect(PixelLayout(image: redrawn) != nil)
    }
}
