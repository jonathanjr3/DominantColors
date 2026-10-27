//
//  ColorFrequency.swift
//  
//
//  Created by Denis Dmitriev on 23.04.2024.
//

import CoreGraphics.CGColor

/// A simple structure containing a color, and a frequency.
public final class ColorFrequency: CustomStringConvertible {
    /// A simple `CGColor` instance.
    public var color: CGColor {
        didSet {
            updateColorCaches()
        }
    }
    
    /// The frequency of the color.
    ///
    /// Shows how many times a color is present in an image.
    public var frequency: CGFloat
    
    /// Parameter of color importance by frequency and normal brightness.
    ///
    /// Calculated based on their human sensitivity to normal color multiplied by the number of `frequency` pixels of this color in the image,
    /// where normal means an average brightness of 50% and saturation of 75% in HSL color.
    /// The closer the brightness is to 50% in HSL color, the greater the coefficient will be. Lighter or darker colors will produce a lower ratio.
    /// The closer the saturation is to 75% in an HSL color, the higher the coefficient will be. Paler or oversaturated colors will produce a lower ratio.
    /// For example, a color HSL(0, 75, 50) with a frequency of 100 pixels in an image will receive `100 * 1 * 1 = 100`.
    public var normal: CGFloat {
        // Multiplied one factor at a time, like the original expression: a different grouping can differ in the last bit.
        return frequency * lightnessFactor * saturationFactor
    }

    /// The parts of `normal` that depend only on `color`. Kept so sorting by `normal` doesn't redo the HSL conversion.
    /// See ``normalLightnessFactor(lightness:)`` and ``normalSaturationFactor(saturation:)``.
    private(set) var lightnessFactor: CGFloat = 0
    private(set) var saturationFactor: CGFloat = 0
    
    /// The components of `color`, kept for breaking ties when sorting, which compares them many times.
    private var components: [CGFloat] = []
    
    /// Updates everything derived from `color`, converting it to HSL only once.
    private func updateColorCaches() {
        let hsl = color.hsl
        shade = ColorShade(hsl: hsl)
        lightnessFactor = Self.normalLightnessFactor(lightness: hsl.lightness)
        saturationFactor = Self.normalSaturationFactor(saturation: hsl.saturation)
        components = color.components ?? []
        cachedLab = nil
    }

    /// The color in CIELAB, converted on first use for the many comparisons made while combining similar colors.
    private var cachedLab: Lab?
    var lab: Lab {
        if let cachedLab { return cachedLab }
        let lab = Lab(color)
        cachedLab = lab
        return lab
    }
    
    public var shade: ColorShade = .white
    
    /// The color this one was added to when similar colors were combined, so its pixels can be taken back out
    /// if it is brought back into the palette.
    var mergedInto: ColorFrequency?
    
    public var description: String {
        return "Color: \(shade.title) (\(color)) - Frequency: \(frequency)"
    }
    
    init(color: CGColor, count: CGFloat) {
        self.frequency = count
        self.color = color
        updateColorCaches()
    }
    

    /// Normal brightness parameter.
    ///
    /// Has a size from 0 to 1.
    ///
    /// Calculated based on their sensitivity to normal color brightness by a person.
    /// Normal brightness is assumed to be 50% brightness in HSL color.
    /// The closer the brightness is to 50% in HSL color, the greater the coefficient will be. Very light or dark colors will give a lower ratio.
    /// For example, the color `HSL(0, 75, 50)` will receive `1`, and the `HSL(0, 25, 75)` color will receive `0.5`.
    static func normalLightnessFactor(lightness: CGFloat) -> CGFloat {
        let lightnessFactor: CGFloat
        if lightness >= 50 {
            lightnessFactor = (50 - (lightness - 50)) / 50
        } else {
            lightnessFactor = (50 - (50 - lightness)) / 50
        }
        return lightnessFactor.rounded(.toNearestOrAwayFromZero, precision: 100)
    }
    
    /// Normal saturation parameter.
    ///
    /// Has a size from 0 to 1.
    ///
    /// Calculated based on their susceptibility to normal human color saturation.
    /// Normal saturation is assumed to be 75% saturation in HSL color.
    /// The closer the saturation is to 75% in an HSL color, the higher the coefficient will be. Paler or oversaturated colors will produce a lower ratio.
    /// For example, the color `HSL(0, 75, 50)` will receive `1`, and the `HSL(0, 25, 75)` color will receive `0.33`.
    static func normalSaturationFactor(saturation: CGFloat) -> CGFloat {
        let saturationFactor: CGFloat
        if saturation >= 75 {
            saturationFactor = (75 - (saturation - 75)) / 75
        } else {
            saturationFactor = (75 - (75 - saturation)) / 75
        }
        return saturationFactor.rounded(.toNearestOrAwayFromZero, precision: 100)
    }
}

extension ColorFrequency: Hashable {
    public func hash(into hasher: inout Hasher) {
        // Not `frequency`: it changes while colors are combined, and a changed hash corrupts a Set holding the object.
        hasher.combine(color)
    }
    
    public static func == (lhs: ColorFrequency, rhs: ColorFrequency) -> Bool {
        lhs.color == rhs.color &&
        lhs.frequency == rhs.frequency
    }
}

extension ColorFrequency {
    
    /// The difference score from `other`, using the CIELAB values both colors keep.
    func difference(from other: ColorFrequency, using formula: DeltaEFormula) -> CGFloat {
        color.difference(from: other.color, using: formula, lab: lab, otherLab: other.lab).associatedValue
    }
    
    /// A total order on colors (by their components, then frequency), used to break ties when sorting.
    ///
    /// Frequency matters when two objects hold the same color, so they still sort the same way every time.
    func isOrderedBeforeByColor(_ other: ColorFrequency) -> Bool {
        let lhs = components, rhs = other.components
        for (l, r) in zip(lhs, rhs) where l != r {
            return l < r
        }
        if lhs.count != rhs.count {
            return lhs.count < rhs.count
        }
        return frequency < other.frequency
    }
}
