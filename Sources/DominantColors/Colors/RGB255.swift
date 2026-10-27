//
//  File.swift
//
//
//  Created by Denis Dmitriev on 26.04.2024.
//

import CoreGraphics.CGColor

struct RGB255: Hashable {
    let red: UInt8
    let green: UInt8
    let blue: UInt8
}

extension RGB255 {
    /// Makes the color in an RGB color space, with each channel rounded to a hundredth.
    func cgColor(colorSpace: CGColorSpace) -> CGColor {
        cgColor(colorSpace: colorSpace, rounding: ChannelRounding(colorSpace: colorSpace))
    }

    /// Makes the color in an RGB color space, with each channel rounded as `rounding` says.
    func cgColor(colorSpace: CGColorSpace, rounding: ChannelRounding) -> CGColor {
        let red = rounding.value(red)
        let green = rounding.value(green)
        let blue = rounding.value(blue)
        let alpha = 1.0
        let components: [CGFloat] = [red, green, blue, alpha]

        return CGColor(colorSpace: colorSpace, components: components) ?? CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    /// Identifies the color `cgColor(colorSpace:rounding:)` makes: neighbouring values that round to the same step share it.
    func cgColorKey(rounding: ChannelRounding) -> Int {
        rounding.step(red) << 16 | rounding.step(green) << 8 | rounding.step(blue)
    }
}

/// How a color space's 0...255 channel values are rounded to hundredths, so that values too close to tell apart make one color.
struct ChannelRounding {
    /// For each 0...255 value: the hundredth it rounds to, and the channel value made from it.
    private let steps: [(step: Int, value: CGFloat)]

    func step(_ channel: UInt8) -> Int { steps[Int(channel)].step }
    func value(_ channel: UInt8) -> CGFloat { steps[Int(channel)].value }

    /// Hundredths of the value itself, for color spaces with a tone curve such as sRGB's, whose steps are about even to the eye.
    static let gammaEncoded = ChannelRounding(steps: (0...255).map { channel in
        let step = Int((CGFloat(channel) / 255 * 100).rounded(.toNearestOrAwayFromZero))
        return (step, CGFloat(step) / 100)
    })

    /// Hundredths of the value with sRGB's tone curve applied, for linear color spaces.
    ///
    /// Linear values crowd the dark colors together: a hundredth of a linear value is already a tenth of the way
    /// from black to white to the eye, so rounding them directly would turn the dark colors to black or merge them.
    static let linear = ChannelRounding(steps: (0...255).map { channel in
        let step = Int((encoded(CGFloat(channel) / 255) * 100).rounded(.toNearestOrAwayFromZero))
        return (step, decoded(CGFloat(step) / 100))
    })

    /// `.linear` for color spaces without a tone curve, `.gammaEncoded` for the others.
    init(colorSpace: CGColorSpace) {
        self = Self.isLinear(colorSpace) ? .linear : .gammaEncoded
    }

    private init(steps: [(step: Int, value: CGFloat)]) {
        self.steps = steps
    }

    /// Whether the color space has no tone curve: its grays then keep their values in linear sRGB.
    ///
    /// Checked by converting grays rather than by name, so linear color spaces from ICC profiles count too.
    private static func isLinear(_ colorSpace: CGColorSpace) -> Bool {
        guard let linearSRGB = CGColorSpace(name: CGColorSpace.extendedLinearSRGB) else { return false }
        return [0.25, 0.5].allSatisfy { (gray: CGFloat) in
            let components: [CGFloat] = colorSpace.model == .monochrome ? [gray, 1] : [gray, gray, gray, 1]
            guard let color = CGColor(colorSpace: colorSpace, components: components),
                  let converted = color.converted(to: linearSRGB, intent: .relativeColorimetric, options: nil),
                  let green = converted.components?.dropFirst().first
            else { return false }
            return abs(green - gray) < 0.01
        }
    }

    /// sRGB's tone curve, from a linear value.
    private static func encoded(_ value: CGFloat) -> CGFloat {
        value <= 0.0031308 ? value * 12.92 : 1.055 * pow(value, 1 / 2.4) - 0.055
    }

    /// The linear value of a value with sRGB's tone curve.
    private static func decoded(_ value: CGFloat) -> CGFloat {
        value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }
}
