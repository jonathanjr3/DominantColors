//
//  ResizeTests.swift
//
//
//  Created by Jonathan Rajya on 26.10.2026.
//

import Testing
import CoreGraphics
@testable import DominantColors

struct ResizeTests {

    private func solidImage(width: Int, height: Int) throws -> CGImage {
        try makeImage(width: width, height: height) {
            $0.setFillColor(srgb(0.2, 0.5, 0.8))
            $0.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    /// A small red square on gray, 10 pixels across, which is one pixel when scaled to 40 x 40, and off the pixel grid.
    private func smallRedSquare() throws -> CGImage {
        try makeImage(width: 400, height: 400) {
            $0.setFillColor(srgb(0.5, 0.5, 0.5))
            $0.fill(CGRect(x: 0, y: 0, width: 400, height: 400))
            $0.setFillColor(srgb(1, 0, 0))
            $0.fill(CGRect(x: 195, y: 195, width: 10, height: 10))
        }
    }

    /// The image's pixels as 8-bit sRGB RGBA, row by row from the top.
    private func pixels(_ image: CGImage) throws -> [UInt8] {
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let sRGB = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(
            data: &pixels,
            width: image.width,
            height: image.height,
            bitsPerComponent: 8,
            bytesPerRow: image.width * 4,
            space: sRGB,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return pixels
    }

    @Test func scalesToTheTargetSizeKeepingTheAspectRatio() throws {
        let resized = try solidImage(width: 400, height: 200).resize(to: CGSize(width: 100, height: 50))

        #expect(resized.width == 100)
        #expect(resized.height == 50)
    }

    @Test func keepsTheColorOfTheImage() throws {
        let resized = try solidImage(width: 400, height: 200).resize(to: CGSize(width: 100, height: 50))

        let colors = try DominantColors.dominantColors(image: resized, quality: .best, maxCount: 1)

        expectRGB(try #require(colors.first?.components), 0.2, 0.5, 0.8)
    }

    @Test func scalesGrayImagesInRGB() throws {
        let gray = try makeImage(width: 400, height: 400, colorSpace: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) {
            $0.setFillColor(gray: 0.5, alpha: 1)
            $0.fill(CGRect(x: 0, y: 0, width: 400, height: 400))
        }

        let resized = gray.resize(to: CGSize(width: 40, height: 40))

        #expect(resized.colorSpace?.model == .rgb)
        #expect(PixelLayout(image: resized) != nil)
    }

    @Test func scales16BitImagesTo8Bit() throws {
        let deep = try makeImage(
            width: 400,
            height: 200,
            bitsPerComponent: 16,
            bitmapInfo: CGBitmapInfo.byteOrder16Little.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        ) {
            $0.setFillColor(srgb(0.2, 0.5, 0.8))
            $0.fill(CGRect(x: 0, y: 0, width: 400, height: 200))
        }

        let resized = deep.resize(to: CGSize(width: 100, height: 50))

        #expect(resized.bitsPerComponent == 8)
        expectRGB(try pixels(resized).map { CGFloat($0) / 255 }, 0.2, 0.5, 0.8)
    }

    /// Transparent areas must stay transparent, so the alpha trim and the pixel counts can still skip them.
    @Test func keepsTransparency() throws {
        let halfTransparent = try makeImage(width: 400, height: 200) {
            $0.setFillColor(srgb(0.2, 0.5, 0.8))
            $0.fill(CGRect(x: 200, y: 0, width: 200, height: 200))
        }

        let pixels = try pixels(halfTransparent.resize(to: CGSize(width: 100, height: 50)))

        let row = 25 * 100 * 4
        #expect(pixels[row + 10 * 4 + 3] == 0)
        #expect(pixels[row + 90 * 4 + 3] == 255)
    }

    /// The fallback draws the same size and colors as the Lanczos filter.
    @Test func drawingGivesTheSameSizeAndColor() throws {
        let drawn = try #require(solidImage(width: 400, height: 200).drawnScaled(width: 100, height: 50))

        #expect(drawn.width == 100)
        #expect(drawn.height == 50)
        expectRGB(try pixels(drawn).map { CGFloat($0) / 255 }, 0.2, 0.5, 0.8)
    }

    /// A small vivid square on gray, about one output pixel across and not aligned to the output grid:
    /// the Lanczos filter keeps more of its color than Core Graphics, which is what keeps palettes vivid.
    @Test func lanczosKeepsSmallVividDetailsMoreVividThanDrawing() throws {
        let square = try smallRedSquare()
        /// How much redder than green the reddest pixel is.
        func reddest(_ image: CGImage) throws -> Int {
            let pixels = try pixels(image)
            return stride(from: 0, to: pixels.count, by: 4).map { Int(pixels[$0]) - Int(pixels[$0 + 1]) }.max() ?? 0
        }

        let lanczos = try #require(square.lanczosScaled(width: 40, height: 40))
        let drawn = try #require(square.drawnScaled(width: 40, height: 40))

        #expect(try reddest(lanczos) > reddest(drawn))
    }

    /// Above ``CGImage/largeImageArea`` pixels an image is first drawn down with Core Graphics to
    /// ``CGImage/largeImageStep`` times the target, then finished with the Lanczos filter; smaller images go straight to Lanczos.
    @Test(arguments: [(400, 300, false), (4_800, 3_600, true)])
    func largeImagesAreDrawnDownFirst(width: Int, height: Int, drawnFirst: Bool) throws {
        #expect((width * height > CGImage.largeImageArea) == drawnFirst)
        let image = try makeImage(width: width, height: height) {
            $0.setFillColor(srgb(0.5, 0.5, 0.5))
            $0.fill(CGRect(x: 0, y: 0, width: width, height: height))
            // Small red squares off the output grid, where the two ways of scaling differ.
            $0.setFillColor(srgb(1, 0, 0))
            for x in stride(from: width / 17, to: width, by: width / 7) {
                $0.fill(CGRect(x: x, y: height / 3, width: width / 90, height: width / 90))
            }
        }
        let (targetWidth, targetHeight) = (100, 75)

        let resized = try pixels(image.resize(to: CGSize(width: targetWidth, height: targetHeight)))

        let direct = try pixels(#require(image.lanczosScaled(width: targetWidth, height: targetHeight)))
        if drawnFirst {
            let step = CGImage.largeImageStep
            let smaller = try #require(image.drawnScaled(width: targetWidth * step, height: targetHeight * step))
            let stepped = try pixels(#require(smaller.lanczosScaled(width: targetWidth, height: targetHeight)))
            #expect(stepped != direct)
            #expect(resized == stepped)
        } else {
            #expect(resized == direct)
        }
    }

    /// Images larger than ``DominantColors/kMeansMaxImageArea`` are scaled down, which must not change the clusters of a plain image.
    @Test(arguments: [(500, 400), (1500, 1000)])
    func kMeansFindsTheColorAtAnySize(width: Int, height: Int) throws {
        let colors = try DominantColors.kMeansClusteringColors(image: solidImage(width: width, height: height), count: 1)

        expectRGB(try #require(colors.first?.components), 0.2, 0.5, 0.8)
    }
}
