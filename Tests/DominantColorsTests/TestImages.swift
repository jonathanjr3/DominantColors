//
//  TestImages.swift
//
//
//  Created by Jonathan Rajya on 27.10.2026.
//

import Testing
import CoreGraphics

/// An opaque sRGB color.
func srgb(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> CGColor {
    CGColor(srgbRed: red, green: green, blue: blue, alpha: 1)
}

/// An image drawn by `fill` in a bitmap context of the given format: 8-bit premultiplied RGBA in sRGB by default.
func makeImage(
    width: Int,
    height: Int,
    bitsPerComponent: Int = 8,
    colorSpace: CGColorSpace? = nil,
    bitmapInfo: UInt32 = CGImageAlphaInfo.premultipliedLast.rawValue,
    fill: (CGContext) -> Void
) throws -> CGImage {
    let space = try #require(colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB))
    let context = try #require(CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: bitsPerComponent,
        bytesPerRow: 0,
        space: space,
        bitmapInfo: bitmapInfo
    ))
    fill(context)
    return try #require(context.makeImage())
}

/// Expects the first three components to be within `tolerance` of the given red, green and blue.
func expectRGB(
    _ components: some Collection<CGFloat>,
    _ red: CGFloat,
    _ green: CGFloat,
    _ blue: CGFloat,
    tolerance: CGFloat = 0.02,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    let rgb = Array(components.prefix(3))
    #expect(rgb.count == 3, sourceLocation: sourceLocation)
    for (component, expected) in zip(rgb, [red, green, blue]) {
        #expect(abs(component - expected) <= tolerance, sourceLocation: sourceLocation)
    }
}
