//
//  PixelLayout.swift
//
//
//  Created by Jonathan Rajya on 26.10.2026.
//

import CoreGraphics

/// Where the 8-bit channels of a pixel sit, for the image formats whose bytes can be read directly.
struct PixelLayout {
    let bytesPerPixel: Int
    let red: Int
    let green: Int
    let blue: Int
    /// `nil` when the image has no alpha, or ignores the byte it keeps for it.
    let alpha: Int?
}

extension PixelLayout {

    /// The layout of an 8-bit RGB (in any byte order) or gray image, or `nil` for any other format,
    /// such as 16-bit, floating-point, CMYK or indexed images.
    init?(image: CGImage) {
        guard image.bitsPerComponent == 8,
              let model = image.colorSpace?.model
        else { return nil }

        let byteOrder = CGImageByteOrderInfo(rawValue: image.bitmapInfo.rawValue & CGBitmapInfo.byteOrderMask.rawValue)
        let alphaInfo = image.alphaInfo
        let hasAlpha = [.premultipliedLast, .premultipliedFirst, .last, .first].contains(alphaInfo)
        let alphaComesFirst = [.premultipliedFirst, .first, .noneSkipFirst].contains(alphaInfo)
        let alphaComesLast = [.premultipliedLast, .last, .noneSkipLast].contains(alphaInfo)

        switch (model, image.bitsPerPixel) {
        case (.rgb, 32) where alphaComesFirst || alphaComesLast:
            // The byte each channel is in, in the order the channels are named, e.g. ARGB or RGBA.
            var (red, green, blue, alpha) = alphaComesFirst ? (1, 2, 3, 0) : (0, 1, 2, 3)
            switch byteOrder {
            case .orderDefault, .order32Big:
                break
            case .order32Little:
                // The 32-bit pixel is stored least significant byte first, so in memory the order is reversed.
                (red, green, blue, alpha) = (3 - red, 3 - green, 3 - blue, 3 - alpha)
            default:
                return nil
            }
            self.init(bytesPerPixel: 4, red: red, green: green, blue: blue, alpha: hasAlpha ? alpha : nil)

        case (.monochrome, 8) where alphaInfo == .none:
            self.init(bytesPerPixel: 1, red: 0, green: 0, blue: 0, alpha: nil)

        case (.monochrome, 16) where alphaComesFirst || alphaComesLast:
            var (gray, alpha) = alphaComesFirst ? (1, 0) : (0, 1)
            switch byteOrder {
            case .orderDefault, .order16Big:
                break
            case .order16Little:
                (gray, alpha) = (alpha, gray)
            default:
                return nil
            }
            self.init(bytesPerPixel: 2, red: gray, green: gray, blue: gray, alpha: hasAlpha ? alpha : nil)

        default:
            return nil
        }
    }

}
