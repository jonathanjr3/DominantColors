//
//  File.swift
//  
//
//  Created by Denis Dmitriev on 03.09.2023.
//

import Accelerate
import CoreImage

extension CGImage {
    
    /// Get the dominant colors of the image.
    ///
    /// Finds the primary colors in an image using color difference formulas.
    /// This avoids having to deal with many shades of the same colors, which often happens when dealing with compression artifacts (jpegs, etc.).
    /// - Parameters:
    ///  - count: the maximum number of colors to extract for the image.
    ///  - options: additional options for extracted colors..
    /// - Returns: colors as an array of `CGColor` instances.
    public func dominantColors(max count: Int = 8, options: [DominantColors.Options] = []) throws -> [CGColor] {
        try DominantColors.dominantColors(image: self, maxCount: count, options: options)
    }
    
    /// Initializes contrast colors from the passed colors.
    /// Colors should be sorted by importance, with the first color being the most important.
    /// This makes it easy to create palettes from a collection of colors.
    ///
    /// - Parameters:
    ///   - darkBackground: Whether the color palette should have a dark background. If set to false, the background can be dark or bright.
    ///   - ignoreContrastRatio: Whether the color palette should ignore the contrast ratio between different colors. It is recommended to set this value to false (the default) if the color palette will be used to display text.
    public func contrastColors(darkBackground: Bool = true, ignoreContrastRatio: Bool = false) -> ContrastColors? {
        guard let dominantColors = try? self.dominantColors() else { return nil }
        let contrastColors = ContrastColors(orderedColors: dominantColors, darkBackground: darkBackground, ignoreContrastRatio: ignoreContrastRatio)
        return contrastColors
    }
    
    var resolution: CGSize {
        return CGSize(width: width, height: height)
    }
    
    func resize(to targetSize: CGSize) -> CGImage {
        guard targetSize != resolution else {
            return self
        }
        
        var ratio: Double = 0.0
        
        // Get ratio (landscape or portrait)
        if width > height {
            ratio = targetSize.width / CGFloat(width)
        } else {
            ratio = targetSize.height / CGFloat(height)
        }
        
        let resizedWidth = max(1, Int((CGFloat(width) * ratio).rounded()))
        let resizedHeight = max(1, Int((CGFloat(height) * ratio).rounded()))

        // Scaled with vImage's Lanczos filter on the CPU. Core Graphics' filter keeps less of the color of small
        // details, so its palettes come out duller. Core Image's Lanczos filter gives the same colors, but uploads the
        // whole image to the GPU: no faster, and 3.5 to 5 times the photo's size in memory, against about 2 for vImage.
        //
        // vImage's cost grows with the image, though: above 16 MP it is slower than Core Image. So a large image is
        // first drawn down to 4 times the target with Core Graphics, which takes no more than one copy of the photo,
        // and vImage makes the last step, which still decides the colors.
        var source = self
        if width * height > Self.largeImageArea, resizedWidth * Self.largeImageStep < width,
           let smallerImage = drawnScaled(width: resizedWidth * Self.largeImageStep, height: resizedHeight * Self.largeImageStep) {
            source = smallerImage
        }
        return source.lanczosScaled(width: resizedWidth, height: resizedHeight)
            ?? source.drawnScaled(width: resizedWidth, height: resizedHeight)
            ?? self
    }
    
    /// The size, in pixels, above which ``resize(to:)`` first draws an image down with Core Graphics.
    static let largeImageArea = 16_000_000
    
    /// How many times the target size ``resize(to:)`` first draws a large image down to.
    static let largeImageStep = 4
    
    /// The image's color space if it's RGB; for gray, the RGB one with the same tone curve (linear sRGB for a linear gray,
    /// sRGB otherwise); sRGB for other color spaces. `nil` only if that color space can't be made.
    var rgbColorSpace: CGColorSpace? {
        switch colorSpace?.model {
        case .rgb?:
            return colorSpace
        // A linear gray's values are linear: taken as sRGB, they would come out far too dark.
        case .monochrome? where colorSpace?.name == CGColorSpace.linearGray:
            return CGColorSpace(name: CGColorSpace.linearSRGB)
        case .monochrome? where colorSpace?.name == CGColorSpace.extendedLinearGray:
            return CGColorSpace(name: CGColorSpace.extendedLinearSRGB)
        default:
            return CGColorSpace(name: CGColorSpace.sRGB)
        }
    }
    
    /// The RGB color spaces to scale the image in: ``rgbColorSpace``, then sRGB if the image's own one can't be used.
    ///
    /// Gray and other non-RGB images are scaled in sRGB, as an 8-bit buffer can't keep their alpha otherwise.
    private var scalingColorSpaces: [CGColorSpace] {
        let colorSpaces = [rgbColorSpace, CGColorSpace(name: CGColorSpace.sRGB)].compactMap { $0 }
        // `rgbColorSpace` is already sRGB for sRGB, most gray and other non-RGB images: no need to try it twice.
        return colorSpaces.count == 2 && colorSpaces[0] == colorSpaces[1] ? [colorSpaces[0]] : colorSpaces
    }
    
    /// Scales the image to the size with vImage's Lanczos filter (Lanczos3 with the default flags), as 8-bit RGBA.
    func lanczosScaled(width scaledWidth: Int, height scaledHeight: Int) -> CGImage? {
        for colorSpace in scalingColorSpaces {
            guard let format = vImage_CGImageFormat(
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                colorSpace: colorSpace,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
            ), var source = try? vImage_Buffer(cgImage: self, format: format)
            else { continue }
            defer { source.free() }
            guard var destination = try? vImage_Buffer(width: scaledWidth, height: scaledHeight, bitsPerPixel: 32) else { return nil }
            defer { destination.free() }
            // The scale works on each channel alike, so the RGBA order of the buffers doesn't matter to it.
            guard vImageScale_ARGB8888(&source, &destination, nil, vImage_Flags(kvImageNoFlags)) == kvImageNoError else { return nil }
            return try? destination.createCGImage(format: format)
        }
        return nil
    }
    
    /// Draws the image at the size with Core Graphics, as 8-bit RGBA.
    func drawnScaled(width scaledWidth: Int, height scaledHeight: Int) -> CGImage? {
        for colorSpace in scalingColorSpaces {
            guard let context = CGContext(
                data: nil,
                width: scaledWidth,
                height: scaledHeight,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { continue }
            context.interpolationQuality = .high
            context.draw(self, in: CGRect(x: 0, y: 0, width: scaledWidth, height: scaledHeight))
            if let drawnImage = context.makeImage() {
                return drawnImage
            }
        }
        return nil
    }
    
}
