//
//  DominantColors+CIE.swift
//
//
//  Created by Denis Dmitriev on 01.05.2024.
//

import Foundation
import CoreGraphics.CGImage

extension DominantColors {
    /// Extract the dominant colors of the image.
    ///
    /// All colors are combined together based on similarity.
    /// This avoids having to deal with many shades of the same colors, which often happens when dealing with compression artifacts (jpegs, etc.).
    /// - Parameters:
    ///  - image: Source image for extract colors.
    ///  - quality: The quality used to determine the dominant colors. A higher quality will yield more accurate results, but will be slower.
    ///  - algorithm: The different algorithms for comparing colors.
    ///  - maxCount: Maximum number of colors for the image. No colors are returned if it isn't positive.
    ///  - options: Some of additional options for removing flowers.
    ///  - sorting: Type of sorting sequence colors.
    ///  - deltaColors: The score that needs to be met to consider two colors similar. The larger the value, the fewer shades will be obtained from the images
    ///     - 10 by default to match similar shades
    ///     - 2.3 approximately corresponds to the minimum difference between colors visible to the human eye.
    ///  - resultLog: Prints a transcript of the results with the total time and number of colors to the console for debug.
    ///  - timeLog: Prints each step of the algorithm with time to the console for debug.
    /// - Returns: The dominant colors as array of `CGColor` instances.
    public static func dominantColors(
        image: CGImage,
        quality: DominantColorQuality = .fair,
        algorithm: DeltaEFormula = .CIE94,
        maxCount: Int = 8,
        options: [Options] = [],
        sorting: Sort = .frequency,
        deltaColors: CGFloat = 10,
        resultLog: Bool = false,
        timeLog: Bool = false
    ) throws -> [CGColor] {
        let dominantColorFrequencies = try dominantColorFrequencies(
            image: image,
            quality: quality,
            formula: algorithm,
            maxCount: maxCount,
            options: options,
            sorting: sorting,
            deltaColors: deltaColors,
            resultLog: resultLog,
            timeLog: timeLog
        )
        let dominantColors = dominantColorFrequencies.map { $0.color }
        return dominantColors
    }
    
    /// Attempts to computes the dominant colors of the image.
    /// This is not the absolute dominant colors, but instead colors that are similar are grouped together.
    /// This avoid having to deal with many shades of the same colors, which are frequent when dealing with compression artifacts (jpeg etc.).
    /// - Parameters:
    ///   - quality: The quality used to determine the dominant colors. A higher quality will yield more accurate results, but will be slower.
    /// - Returns: The dominant colors as an ordered array of `ColorFrequency` instances, where the first element is the most common one. The frequency is represented as a percentage ranging from 0 to 1.
    static func dominantColorFrequencies(
        image: CGImage,
        quality: DominantColorQuality = .fair,
        formula: DeltaEFormula = .CIE76,
        maxCount: Int = 99,
        options: [Options] = [],
        sorting: Sort = .frequency,
        deltaColors: CGFloat = 10,
        resultLog: Bool = false,
        timeLog: Bool = false
    ) throws -> [ColorFrequency] {
        // Combining colors never leaves none of them, so it would go on forever.
        guard maxCount > 0 else { return [] }
        let startTime = DispatchTime.now()
        var processTime = startTime
        // ------
        // Step 1: Resize, Pixellate, Crop the image based on the requested quality
        // ------
        var image = image
        switch quality {
        case .low, .fair, .high:
            image = ImageFilter.resizeFilter(image: image, by: quality)
            image = try ImageFilter.pixellate(image: image, by: .best)
            image = try ImageFilter.cropAlpha(image: image)
        case .best:
            break
        }
        image = try ImageFilter.readablePixels(image: image)
        if timeLog { Self.log(from: &processTime, label: "Step 1. Prepare image.") }
                
        // ------
        // Step 2: Count the pixels of each color.
        // ------
        let colorCounts: [RGB255: Int]
        switch quality {
        case .low, .fair, .high:
            let pixelSize = DominantColorQuality.best.pixellateScale.intValue
            colorCounts = try extractColors(pixellate: image, pixelSize: pixelSize)
        case .best:
            colorCounts = try extractColors(image)
        }
        if timeLog { Self.log(from: &processTime, label: "Step 2. Get colors from pixels.") }
        
        // ------
        // Step 3: Filtering pixel colors into shades. Remove colors that are barely present on the image.
        // ------
        
        // The colors are RGB, so a gray image's colors are made in the RGB color space with the same tone curve.
        let colorSpace = image.rgbColorSpace ?? CGColorSpaceCreateDeviceRGB()
        let minCountThreshold: Int // Minimum number of pixels for color
        switch quality {
        case .low, .fair, .high:
            minCountThreshold = 1
        case .best:
            minCountThreshold = 4
        }
        let colorShades = filterColorsByShade(colorCounts, colorSpace: colorSpace, minCount: minCountThreshold, flags: options)
        if timeLog { Self.log(from: &processTime, label: "Step 3. Filter colors by shade.") }
        
        // ------
        // Step 4: Sort the remaining colors by frequency and normality. Leave only the most normal and frequently occurring colors.
        // ------
        let sortedColors = colorShades.mapValues { colorFrequenciesSet in
            switch quality {
            case .low, .fair, .high:
                return colorFrequenciesSet
                    .sortedDescending(by: { $0.normal })
            case .best:
                let maxNumberOfColors = 100
                let colorFrequenciesArray = colorFrequenciesSet
                    .sortedDescending(by: { $0.normal })
                    .prefix(maxNumberOfColors)
                return Array(colorFrequenciesArray)
            }
        }
        if timeLog { Self.log(from: &processTime, label: "Step 4. Sorting by normal.") }
        
        // ------
        // Step 5: Combine similar colors for each shade together.
        // ------
        let dominantColorsByShade = sortedColors.mapValues { colorFrequencies in
            let dominantColors = combine(colorFrequencies: colorFrequencies, with: formula, by: deltaColors)
                .sortedDescending(by: { $0.normal })
            // We increase the difference to combine colors until there are less than max count shades left in each shade.
            return combine(dominantColors, until: maxCount, with: formula, from: deltaColors + 1)
        }
        if timeLog { Self.log(from: &processTime, label: "Step 5. Combine similar colors by shade.") }
        
        // ------
        // Step 6: Let's combine the colors from all the shades together and combine them with each other for now.
        //         We will combine until we get the requested number of colors.
        // ------
        
        var dominantColors = combineShades(dominantColorsByShade, maxCount: maxCount, formula: formula, deltaColors: deltaColors)
        if timeLog { Self.log(from: &processTime, label: "Step 6. Combine similar colors.") }
        
        // ------
        // Step 6.1: Add color if the combination results in few colors.
        // ------
        if dominantColors.count < maxCount {
            let countForAdd = maxCount - dominantColors.count
            let additionalColors = getAdditionalColors(count: countForAdd, current: dominantColors, from: dominantColorsByShade, formula: formula, deltaColors: deltaColors)
            dominantColors.append(contentsOf: additionalColors)
        }
        if timeLog { Self.log(from: &processTime, label: "Step 6.1. Add colors if count less.") }
        
        // ------
        // Step 7: Let's sort the colors by the requested type.
        // ------
        
        switch sorting {
        case .darkness:
            dominantColors = dominantColors.sortedAscending(by: { $0.color.relativeLuminance })
        case .lightness:
            dominantColors = dominantColors.sortedDescending(by: { $0.color.relativeLuminance })
        case .frequency:
            dominantColors = dominantColors.sorted(by: { (lhs, rhs) -> Bool in
                lhs.frequency > rhs.frequency
            })
        }
        if timeLog { Self.log(from: &processTime, label: "Step 7. Final sorting.") }
        
        // ------
        // Step 8: Calculate the frequency of colors as a percentage.
        // ------
        
        /// The total count of colors
        let dominantColorsTotalCount = dominantColors.reduce(into: 0) { (result, colorFrequency) in
            result += colorFrequency.frequency
        }
        
        dominantColors = dominantColors.enumerated().map({ (index, colorFrequency) -> ColorFrequency in
            let percentage = (100.0 / (dominantColorsTotalCount / colorFrequency.frequency) / 100.0).rounded(.up, precision: 100)
            
            return ColorFrequency(color: colorFrequency.color, count: percentage)
        })
        if timeLog { Self.log(from: &processTime, label: "Step 8. Calculate the frequency of colors as a percentage.") }
        
        // ------
        // Final: Calculate the frequency of colors as a percentage.
        // ------
        if resultLog {
            let extractTime = Self.seconds(since: startTime)
            print("DominantColor extract colors: \(dominantColors.map({ $0.shade })), count: \(dominantColors.count), time: \(extractTime)s")
        }
        
        return dominantColors
    }
    
    /// Seconds since `time`, rounded to milliseconds. `DispatchTime` is monotonic, unlike wall-clock time.
    private static func seconds(since time: DispatchTime) -> Double {
        (Double(DispatchTime.now().uptimeNanoseconds - time.uptimeNanoseconds) / 1_000_000_000)
            .rounded(.toNearestOrAwayFromZero, precision: 1000)
    }
    
    private static func log(from time: inout DispatchTime, label: String) {
        print("\(label) ⏱️: \(seconds(since: time))s")
        time = DispatchTime.now()
    }
    
    /// Combines colors that are similar
    ///
    /// - Parameters:
    ///   - colors: Colors type class `ColorFrequency` by pixel in image.
    ///   - formula: The different algorithms for comparing colors.
    ///   - delta: The score that needs to be met to consider two colors similar.
    ///
    /// - Returns: The main dominant colors on the picture. Each merged color's `mergedInto` is the color it was added to.
    private static func combine(colorFrequencies: [ColorFrequency], with formula: DeltaEFormula, by delta: CGFloat = 10.0) -> [ColorFrequency] {
        /// The main dominant colors on the picture, in the order they were found.
        var dominantColors = [ColorFrequency]()
        
        /// The score that needs to be met to consider two colors similar.
        let colorDifferenceScoreThreshold = delta
        
        // Combines colors that are similar.
        for colorFrequency in colorFrequencies {
            var bestMatch: (score: CGFloat, colorFrequency: ColorFrequency)?
            
            // Проход по уже добавленным цветам на лучшее соответсвие
            for dominantColor in dominantColors {
                let differenceScore = colorFrequency.difference(from: dominantColor, using: formula)
                if differenceScore < bestMatch?.score ?? CGFloat(Int.max) {
                    bestMatch = (differenceScore, dominantColor)
                }
            }
            
            if let bestMatch, bestMatch.score < colorDifferenceScoreThreshold {
                // Если соответсвие с другими цветами найдено, то увеличиваем счетчик пикселей этого цвета
                bestMatch.colorFrequency.frequency += colorFrequency.frequency
                colorFrequency.mergedInto = bestMatch.colorFrequency
            } else {
                // Если соответсвие с другими цветами не найдены, то это новый доминирующий цвет
                dominantColors.append(colorFrequency)
            }
        }
        
        return dominantColors.sortedDescending(by: { $0.frequency })
    }
    
    /// Combines the colors of all the shades together until there are no more than `maxCount` of them.
    ///
    /// The colors merged away keep their `mergedInto`, which ``getAdditionalColors(count:current:from:formula:deltaColors:)``
    /// needs to bring them back.
    static func combineShades(
        _ dominantColorsByShade: [ColorShade: [ColorFrequency]],
        maxCount: Int,
        formula: DeltaEFormula,
        deltaColors: CGFloat
    ) -> [ColorFrequency] {
        // Walk the shades in a fixed order: dictionary order changes from run to run.
        let dominantColors = ColorShade.allCases.flatMap({ dominantColorsByShade[$0] ?? [] })
            .sortedDescending(by: { $0.normal })
        return combine(dominantColors, until: maxCount, with: formula, from: deltaColors)
    }

    /// Combines the colors again and again, with a delta one larger each time starting from `delta`,
    /// until there are no more than `maxCount` of them.
    private static func combine(_ colorFrequencies: [ColorFrequency], until maxCount: Int, with formula: DeltaEFormula, from delta: CGFloat) -> [ColorFrequency] {
        var dominantColors = colorFrequencies
        var delta = delta
        while dominantColors.count > maxCount {
            dominantColors = combine(colorFrequencies: dominantColors, with: formula, by: delta)
                .sortedDescending(by: { $0.normal })
            delta += 1
        }
        return dominantColors
    }

    /// Makes a `ColorFrequency` for each color with at least `minCount` pixels.
    ///
    /// Neighbouring 0...255 values can round to the same `CGColor`; their pixels are added together
    /// so that no two objects hold the same color.
    private static func colorFrequencies(_ colorCounts: [RGB255: Int], colorSpace: CGColorSpace, minCount: Int) -> [ColorFrequency] {
        let rounding = ChannelRounding(colorSpace: colorSpace)
        var counts = [Int: (color: RGB255, count: Int)]()
        for (color, count) in colorCounts where count >= minCount {
            counts[color.cgColorKey(rounding: rounding), default: (color, 0)].count += count
        }
        return counts.values.map { ColorFrequency(color: $0.color.cgColor(colorSpace: colorSpace, rounding: rounding), count: CGFloat($0.count)) }
    }
    
    /// Filter colors by shades on the image.
    ///
    /// - Parameters:
    ///  - minCount: Minimum count pixels for color
    static func filterColorsByShade(_ colorCounts: [RGB255: Int], colorSpace: CGColorSpace, minCount: Int = 1, flags: [DominantColors.Options]) -> [ColorShade: Set<ColorFrequency>] {
        var filteredColors = [ColorShade: Set<ColorFrequency>]()
        ColorShade.allCases.forEach { shade in
            filteredColors[shade] = Set<ColorFrequency>()
        }
        
        for colorFrequency in colorFrequencies(colorCounts, colorSpace: colorSpace, minCount: minCount) {
            if flags.contains(.excludeBlack) {
                if colorFrequency.shade == .black { continue }
            }
            
            if flags.contains(.excludeWhite) {
                if colorFrequency.shade == .white { continue }
            }
            
            if flags.contains(.excludeGray) {
                if colorFrequency.shade == .gray { continue }
            }
            
            filteredColors[colorFrequency.shade]?.insert(colorFrequency)
        }
        
        return filteredColors
    }
    
    /// Extract colors pixel by pixel with counting
    static func extractColors(_ image: CGImage) throws -> [RGB255: Int] {
        try countColors(in: image, step: 1, inset: 0)
    }

    /// Extract colors from pixellate image with counting
    static func extractColors(pixellate image: CGImage, pixelSize: Int) throws -> [RGB255: Int] {
        guard pixelSize > 0 else { throw ImageColorError.cgImageDataFailure }
        return try countColors(in: image, step: pixelSize, inset: pixelSize / 2)
    }
    
    /// Counts the colors of the pixels `step` apart, starting `inset` pixels from the top left corner.
    ///
    /// Pixels that are less than 60% opaque (alpha 150 / 255) are not counted.
    private static func countColors(in image: CGImage, step: Int, inset: Int) throws -> [RGB255: Int] {
        guard let layout = PixelLayout(image: image),
              let cfData = image.dataProvider?.data,
              let data = CFDataGetBytePtr(cfData)
        else { throw ImageColorError.cgImageDataFailure }

        let width = image.width
        let height = image.height
        let bytesPerRow = image.bytesPerRow
        let dataLength = CFDataGetLength(cfData)
        // Counted by the color packed into one number, which hashes much faster than an `RGB255`.
        // Reserving room up front saves growing the table over and over; 65,536 entries take about 1 MB.
        var counts = [UInt32: Int]()
        counts.reserveCapacity(min((height / step) * (width / step), 1 << 16))

        // Only whole blocks of `step` pixels are sampled, as before: a partial block at the edge is skipped.
        for y in stride(from: inset, to: height / step * step, by: step) {
            for x in stride(from: inset, to: width / step * step, by: step) {
                let pixelStart = y * bytesPerRow + x * layout.bytesPerPixel

                // Ensure we don't access beyond data bounds
                guard pixelStart + layout.bytesPerPixel <= dataLength else { continue }

                if let alpha = layout.alpha, data[pixelStart + alpha] <= 150 { continue }

                let packedColor = UInt32(data[pixelStart + layout.red]) << 16
                    | UInt32(data[pixelStart + layout.green]) << 8
                    | UInt32(data[pixelStart + layout.blue])
                counts[packedColor, default: 0] += 1
            }
        }

        var colorsOnImage = [RGB255: Int](minimumCapacity: counts.count)
        for (packedColor, count) in counts {
            colorsOnImage[RGB255(red: UInt8(packedColor >> 16 & 0xFF), green: UInt8(packedColor >> 8 & 0xFF), blue: UInt8(packedColor & 0xFF))] = count
        }
        return colorsOnImage
    }

    /// Black filter in colors
    ///
    /// Remove all color less than maximum lightness
    ///
    /// - parameters:
    /// - lightness: The maximum black brightness ranges from 0 to 100, where 0 is completely black and 100 is completely white.
    @discardableResult
    static func removeBlack(max lightness: CGFloat = 5, colors: inout [ColorFrequency]) -> [ColorFrequency] {
        var removedColors = [ColorFrequency]()
        colors.removeAll { color in
            let isBlack = color.color.hsl.lightness.rounded(.toNearestOrAwayFromZero) <= lightness
            if isBlack { removedColors.append(color) }
            return isBlack
        }
        return removedColors
    }
    
    /// White filter in colors
    ///
    /// Remove any colors that are above the minimum brightness.
    ///
    /// - parameters:
    /// - lightness: The maximum black brightness ranges from 0 to 100, where 0 is completely black and 100 is completely white.
    @discardableResult
    static func removeWhite(min lightness: CGFloat = 95, colors: inout [ColorFrequency]) -> [ColorFrequency] {
        var removedColors = [ColorFrequency]()
        colors.removeAll { color in
            let isWhite = color.color.hsl.lightness.rounded(.toNearestOrAwayFromZero) >= lightness
            if isWhite { removedColors.append(color) }
            return isWhite
        }
        return removedColors
    }
    
    /// Black filter in colors
    ///
    /// Remove all colors whose difference in black is less than the color delta
    ///
    /// - parameters:
    /// - delta: Maximum black delta difference.
    @discardableResult
    static func removeBlack(delta: CGFloat, colors: inout [ColorFrequency], using formula: DeltaEFormula = .CIE76) -> [ColorFrequency] {
        remove(near: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1.0), delta: delta, colors: &colors, using: formula)
    }
    
    /// White filter in colors
    ///
    /// Remove all colors whose difference in black is less than the color delta
    ///
    /// - parameters:
    /// - delta: Maximum white delta difference.
    @discardableResult
    static func removeWhite(delta: CGFloat, colors: inout [ColorFrequency], using formula: DeltaEFormula = .CIE76) -> [ColorFrequency] {
        remove(near: CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1.0), delta: delta, colors: &colors, using: formula)
    }
    
    /// Removes the colors closer than `delta` to `reference`, and returns them.
    private static func remove(near reference: CGColor, delta: CGFloat, colors: inout [ColorFrequency], using formula: DeltaEFormula) -> [ColorFrequency] {
        let referenceLab = Lab(reference)
        var removedColors = [ColorFrequency]()
        colors.removeAll { color in
            let difference = reference.difference(from: color.color, using: formula, lab: referenceLab, otherLab: color.lab)
            guard !difference.associatedValue.isNaN else { return false }
            if difference.associatedValue < delta {
                removedColors.append(color)
                return true
            } else {
                return false
            }
        }
        return removedColors
    }
    
    /// Adds missing colors from those not included in the selection
    ///
    /// Colors closer than `deltaColors` to one already chosen are skipped, so the palette doesn't get near-duplicates.
    ///
    /// A color brought back was merged into another one, which counts its pixels.
    /// Its pixels are taken back out of that color, and of every color that one was merged into in turn,
    /// so that no pixel is counted twice.
    static func getAdditionalColors(
        count: Int,
        current dominantColors: [ColorFrequency],
        from dominantColorsByShade: [ColorShade: [ColorFrequency]],
        formula: DeltaEFormula,
        deltaColors: CGFloat
    ) -> [ColorFrequency] {
        var result = [ColorFrequency]()
        
        let sortedColorShades = Array(dominantColorsByShade.keys).sorted()
        colorShadeLoop: for colorShade in sortedColorShades {
            guard let dominantColorsOfShade = dominantColorsByShade[colorShade] else { continue }
            for colorFrequency in dominantColorsOfShade.sortedDescending(by: { $0.normal }) {
                func isNear(_ chosen: ColorFrequency) -> Bool {
                    chosen === colorFrequency || colorFrequency.difference(from: chosen, using: formula) < deltaColors
                }
                guard !dominantColors.contains(where: isNear), !result.contains(where: isNear) else { continue }
                var mergedColor = colorFrequency.mergedInto
                colorFrequency.mergedInto = nil
                while let into = mergedColor {
                    into.frequency -= colorFrequency.frequency
                    mergedColor = into.mergedInto
                }
                result.append(colorFrequency)
                if result.count >= count { break colorShadeLoop }
            }
        }
        
        return result
    }

}

extension Sequence where Element == ColorFrequency {
    
    /// Sorts from the largest `value` to the smallest.
    ///
    /// Many colors share a value (for example a frequency of 1), and sets and dictionaries enumerate in a different
    /// order on every run, so ties are broken by the color itself to keep the result the same every time.
    func sortedDescending(by value: (ColorFrequency) -> CGFloat) -> [ColorFrequency] {
        sorted { lhs, rhs in
            let (lhsValue, rhsValue) = (value(lhs), value(rhs))
            return lhsValue != rhsValue ? lhsValue > rhsValue : lhs.isOrderedBeforeByColor(rhs)
        }
    }
    
    /// Sorts from the smallest `value` to the largest, breaking ties by color.
    func sortedAscending(by value: (ColorFrequency) -> CGFloat) -> [ColorFrequency] {
        sorted { lhs, rhs in
            let (lhsValue, rhsValue) = (value(lhs), value(rhs))
            return lhsValue != rhsValue ? lhsValue < rhsValue : lhs.isOrderedBeforeByColor(rhs)
        }
    }
}
