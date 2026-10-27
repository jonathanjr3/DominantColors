//
//  DominantColors+CIKMeans.swift
//
//
//  Created by Denis Dmitriev on 01.05.2024.
//

import Foundation
import CoreImage

extension DominantColors {
    /// Extract the dominant colors of the image.
    ///
    /// Finds the dominant colors of an image by using using a k-means clustering algorithm.
    /// - Parameters:
    ///  - image: Source image for extract colors.
    ///  - count: Number of colors for the image.
    ///  - sorting: Type of sorting sequence colors.
    /// - Returns: Cluster average colors as an array of `CGColor` instances.
    public static func kMeansClusteringColors(
        image: CGImage,
        quality: DominantColorQuality = .fair,
        count: Int = 8,
        sorting: Sort = .frequency
    ) throws -> [CGColor] {
        let kMeansClusteringColors = try kMeansClustering(image: image, with: quality, count: count, sorting: sorting)
        return kMeansClusteringColors
    }
    
    static func kMeansClustering(
        image: CGImage,
        with quality: DominantColorQuality,
        count: Int,
        sorting: Sort = .frequency
    ) throws -> [CGColor] {
        guard count > 0 else { return [] }
        // CIKMeans reads every pixel: a 12 MP photo needs about 2.5 GB at the peak.
        // Clusters found in a million pixels fit the image as well, for a fifth of the memory and time.
        let image = image.resolution.area > kMeansMaxImageArea
            ? image.resize(to: image.resolution.transformToFit(in: kMeansMaxImageArea))
            : image
        let ciImage = CIImage(cgImage: image)
        let filter = "CIKMeans"
        guard let kMeansFilter = CIFilter(name: filter) else {
            throw ImageColorError.ciFilterCreateFailure(filter: filter)
        }
        
        let clusterCount = count

        kMeansFilter.setValue(ciImage, forKey: kCIInputImageKey)
        kMeansFilter.setValue(CIVector(cgRect: ciImage.extent), forKey: "inputExtent")
        kMeansFilter.setValue(clusterCount, forKey: "inputCount")
        kMeansFilter.setValue(quality.kMeansInputPasses, forKey: "inputPasses")
        kMeansFilter.setValue(NSNumber(value: true), forKey: "inputPerceptual")

        guard var outputImage = kMeansFilter.outputImage else {
            throw ImageColorError.outputImageFailure
        }
        
        outputImage = outputImage.settingAlphaOne(in: outputImage.extent)
        
        // With `inputPerceptual`, the clusters come out already gamma-encoded as sRGB, but Core Image takes them
        // for linear values: rendering them to sRGB would encode them a second time and make every color too light.
        // Rendering them as linear sRGB leaves the values as they are, and they are sRGB colors.
        guard let linearSRGB = CGColorSpace(name: CGColorSpace.linearSRGB),
              let sRGB = CGColorSpace(name: CGColorSpace.sRGB)
        else { throw ImageColorError.ciImageFailure }

        let context = ImageFilter.ciContext
        var bitmap = [UInt8](repeating: 0, count: 4 * clusterCount)
        
        context.render(outputImage, toBitmap: &bitmap, rowBytes: 4 * clusterCount, bounds: outputImage.extent, format: CIFormat.RGBA8, colorSpace: linearSRGB)
        
        var dominantColors = [CGColor]()

        for i in 0..<clusterCount {
            let red: CGFloat = CGFloat(bitmap[i * 4 + 0]) / 255.0
            let green: CGFloat = CGFloat(bitmap[i * 4 + 1]) / 255.0
            let blue: CGFloat = CGFloat(bitmap[i * 4 + 2]) / 255.0
            let alpha: CGFloat = CGFloat(bitmap[i * 4 + 3]) / 255.0
            
            let components: [CGFloat] = [red, green, blue, alpha]
            
            guard let color = CGColor(colorSpace: sRGB, components: components)
            else { throw ImageColorError.cgColorFailure }
            
            dominantColors.append(color)
        }
        
        switch sorting {
        case .darkness:
            dominantColors = dominantColors.sorted(by: { (lhs, rhs) -> Bool in
                lhs.lightness < rhs.lightness
            })
        case .lightness:
            dominantColors = dominantColors.sorted(by: { (lhs, rhs) -> Bool in
                lhs.lightness > rhs.lightness
            })
        case .frequency:
            break
        }
        
        return dominantColors
    }
}

extension DominantColors {
    /// The largest image, in pixels, that k-means clustering runs on; larger images are scaled down first.
    static let kMeansMaxImageArea: CGFloat = 1_000_000
}
