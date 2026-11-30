import ImageIO
import UIKit

/// A value snapshot, independent of the live camera and review state.
struct CapturePhotoProcessor: Sendable {
    let photoFilterSettings: PhotoFilterSettings
    let capturePolishChoice: CapturePolishChoice
    let capturePolishStrength: Int
    let enhanceSettings: EnhanceSettings
    let capturePortraitBeautifySettings: BeautifySettings
    let captureLandscapeBeautifySettings: BeautifySettings
    let digitalDepthBlurLevel: Int
    let digitalDepthFocusPoint: CGPoint?
    let measurements: Measurements
    let signature: UIImage?

    func finalize(_ originalData: Data) -> Data {
        let appliesPolish = capturePolishChoice != .off
        let appliesDepthBlur = digitalDepthBlurLevel > 0
        let appliesWatermark = signature != nil
        guard photoFilterSettings.isActive || appliesPolish || appliesDepthBlur || appliesWatermark else {
            return originalData
        }
        return autoreleasepool {
            guard var finalizedImage = UIImage(data: originalData) else { return originalData }
            finalizedImage = autoreleasepool {
                PhotoFilterEngine().apply(to: finalizedImage, settings: photoFilterSettings)
            }

            switch capturePolishChoice {
            case .off:
                break
            case .generalEnhance:
                var settings = enhanceSettings
                settings.strength = capturePolishStrength
                finalizedImage = autoreleasepool {
                    EnhanceEngine().apply(to: finalizedImage, measurements: measurements, settings: settings).image
                }
            case .portraitPolish:
                var settings = capturePortraitBeautifySettings
                settings.landscapeSkyEnabled = false
                settings.landscapeColorEnabled = false
                finalizedImage = autoreleasepool {
                    BeautifyEngine().apply(to: finalizedImage, measurements: measurements, settings: settings).image
                }
            case .landscapePolish:
                var settings = captureLandscapeBeautifySettings
                settings.faceBrightnessEnabled = false
                settings.skinSmoothingEnabled = false
                settings.blemishReductionEnabled = false
                settings.eyeEnlargementEnabled = false
                settings.lipPlumpingEnabled = false
                finalizedImage = autoreleasepool {
                    BeautifyEngine().apply(to: finalizedImage, measurements: measurements, settings: settings).image
                }
            }

            if appliesDepthBlur {
                finalizedImage = autoreleasepool {
                    DepthBlurEngine().apply(
                        to: finalizedImage, measurements: measurements,
                        focusPoint: digitalDepthFocusPoint, level: digitalDepthBlurLevel
                    )
                }
            }

            if appliesWatermark {
                finalizedImage = autoreleasepool {
                    signature.map { DaliWatermarkRenderer.apply(to: finalizedImage, signature: $0) } ?? finalizedImage
                }
            }

            return finalizedImage.jpegData(compressionQuality: 0.95) ?? originalData
        }
    }

    /// Decode directly at the display size, without allocating a full-size bitmap.
    static func previewData(from data: Data, maximumDimension: Int) -> Data? {
        autoreleasepool {
            guard let source = CGImageSourceCreateWithData(data as CFData, [
                kCGImageSourceShouldCache: false
            ] as CFDictionary), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maximumDimension,
                kCGImageSourceShouldCacheImmediately: true
            ] as CFDictionary) else { return nil }
            return UIImage(cgImage: image).jpegData(compressionQuality: 0.88)
        }
    }
}
