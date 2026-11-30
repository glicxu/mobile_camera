import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit
import Vision

struct BeautifyEngine {
    private let context = CIContext(options: [.useSoftwareRenderer: false])

    static func portraitMaskWeights(strength: Double) -> (skin: Double, protected: Double) {
        // Only the Max preset uses the approved 65/35 treatment. Keeping this
        // as a hard boundary preserves the established appearance of levels
        // 1–4 instead of gradually changing Glam as it approaches Max.
        guard strength >= 0.999 else { return (1, 0) }
        return (0.65, 0.35)
    }

    func apply(to image: UIImage, measurements: Measurements, settings: BeautifySettings) -> (image: UIImage, result: BeautifyResult) {
        let strength = settings.normalizedStrength
        let skyApplied = settings.landscapeSkyEnabled && measurements.skyOrOpenAreaRatio >= 0.08
        let landscapeColorApplied = settings.landscapeColorEnabled
        let landscapeApplied = skyApplied || landscapeColorApplied
        let result = BeautifyResult(
            settings: settings,
            faceDetected: measurements.faceBox != nil,
            personDetected: measurements.personBox != nil,
            landscapeApplied: landscapeApplied,
            landscapeColorApplied: landscapeColorApplied,
            skyApplied: skyApplied,
            debugValues: debugValues(for: measurements, settings: settings)
        )

        guard strength > 0, let input = CIImage(image: image) else {
            return (image, result)
        }

        var output = input

        if landscapeApplied {
            output = polishLandscape(
                in: output,
                extent: input.extent,
                strength: strength,
                openAreaRatio: measurements.skyOrOpenAreaRatio,
                enrichColor: landscapeColorApplied,
                enhanceSky: skyApplied
            ) ?? output
        }

        if let face = measurements.faceBox {
            let skinMask = skinMask(
                source: input,
                extent: input.extent,
                normalizedTopLeftRect: face.rect,
                landmarks: measurements.faceLandmarks,
                strength: strength
            )

            if settings.faceBrightnessEnabled, let skinMask {
                output = brightenSkin(
                    in: output,
                    mask: skinMask,
                    strength: strength
                ) ?? output
            }

            if settings.blemishReductionEnabled, let skinMask {
                output = reduceBlemishes(
                    in: output,
                    extent: input.extent,
                    mask: skinMask,
                    strength: strength
                ) ?? output
            }

            if settings.skinSmoothingEnabled, let skinMask {
                output = smoothSkin(
                    in: output,
                    extent: input.extent,
                    faceRect: face.rect,
                    mask: skinMask,
                    strength: strength
                ) ?? output
            }

            output = reshapeFeatures(
                in: output,
                extent: input.extent,
                faceRect: face.rect,
                faceAnalysis: measurements.faceAnalysis,
                landmarks: measurements.faceLandmarks,
                settings: settings
            )
        }

        guard let cgImage = context.createCGImage(output.cropped(to: input.extent), from: input.extent) else {
            return (image, result)
        }

        return (UIImage(cgImage: cgImage, scale: image.scale, orientation: image.imageOrientation), result)
    }

    /// Enhances sky colors and definition in clouds already present in the photo.
    /// The chroma mask and upper-frame gradient keep the adjustment away from
    /// people and most foreground objects; this does not synthesize new clouds.
    private func polishLandscape(
        in image: CIImage,
        extent: CGRect,
        strength: Double,
        openAreaRatio: Double,
        enrichColor: Bool,
        enhanceSky: Bool
    ) -> CIImage? {
        // Landscape levels intentionally run hotter than portrait levels.
        // Level 3 maps to the former level-5 treatment; levels 4–5 extend
        // beyond it for a deliberately dramatic, stylized result.
        let landscapeStrength: Double
        if strength <= 0.6 {
            landscapeStrength = strength / 0.6
        } else {
            landscapeStrength = 1 + (strength - 0.6) * 0.875
        }
        var scene = image

        if enrichColor {
            let vibrance = CIFilter.vibrance()
            vibrance.inputImage = scene
            vibrance.amount = Float(0.16 + 0.42 * landscapeStrength)
            scene = vibrance.outputImage ?? scene

            let controls = CIFilter.colorControls()
            controls.inputImage = scene
            controls.contrast = Float(1 + 0.07 * landscapeStrength)
            controls.saturation = Float(1 + 0.08 * landscapeStrength)
            scene = controls.outputImage ?? scene
        }

        guard enhanceSky else { return scene.cropped(to: extent) }
        guard let mask = skyMask(for: image, extent: extent) else { return scene.cropped(to: extent) }
        let confidence = min(1, max(0.25, (openAreaRatio - 0.08) / 0.42))
        let skyCurve = pow(landscapeStrength, 1.3)
        // The high-end term deliberately accelerates levels 4–5. Level 3 is
        // vivid and usable, level 4 is dramatic, and level 5 is intentionally
        // stylized rather than natural.
        let highEndBoost = pow(landscapeStrength, 4)

        let channelMix = CIFilter.colorMatrix()
        channelMix.inputImage = scene
        channelMix.rVector = CIVector(x: max(0.15, 1 - 0.18 * skyCurve - 0.20 * highEndBoost), y: 0, z: 0, w: 0)
        channelMix.gVector = CIVector(x: 0, y: max(0.55, 1 - 0.03 * skyCurve - 0.08 * highEndBoost), z: 0, w: 0)
        channelMix.bVector = CIVector(x: 0, y: 0, z: min(3.2, 1 + 0.35 * skyCurve + 0.55 * highEndBoost), w: 0)
        channelMix.biasVector = CIVector(x: 0, y: 0, z: min(0.25, 0.02 * skyCurve + 0.10 * highEndBoost), w: 0)
        guard var adjusted = channelMix.outputImage else { return nil }

        let vibrance = CIFilter.vibrance()
        vibrance.inputImage = adjusted
        vibrance.amount = Float(min(1.8, 0.28 + 0.55 * skyCurve + 0.45 * highEndBoost))
        adjusted = vibrance.outputImage ?? adjusted

        let skyColor = CIFilter.colorControls()
        skyColor.inputImage = adjusted
        skyColor.contrast = Float(min(1.5, 1 + 0.10 * skyCurve + 0.12 * highEndBoost))
        skyColor.saturation = Float(min(2.2, 1 + 0.28 * skyCurve + 0.35 * highEndBoost))
        adjusted = skyColor.outputImage ?? adjusted

        let cloudDetail = CIFilter.highlightShadowAdjust()
        cloudDetail.inputImage = adjusted
        cloudDetail.shadowAmount = Float(0.08 * skyCurve)
        cloudDetail.highlightAmount = Float(max(0.20, 1 - 0.30 * skyCurve - 0.18 * highEndBoost))
        adjusted = cloudDetail.outputImage ?? adjusted

        let crispness = CIFilter.unsharpMask()
        crispness.inputImage = adjusted
        crispness.radius = Float(1.1 + 1.8 * skyCurve)
        crispness.intensity = Float(0.12 + 0.35 * skyCurve + 0.20 * highEndBoost)
        adjusted = crispness.outputImage?.cropped(to: extent) ?? adjusted

        return blend(
            adjusted,
            over: scene,
            mask: maskWithOpacity(mask, opacity: min(1, (0.50 + 0.50 * skyCurve) * confidence))
        )?.cropped(to: extent)
    }

    private func skyMask(for image: CIImage, extent: CGRect) -> CIImage? {
        let blueAndCloudMask = CIFilter.colorMatrix()
        blueAndCloudMask.inputImage = image
        blueAndCloudMask.rVector = CIVector(x: -0.45, y: -0.45, z: -0.45, w: 0)
        blueAndCloudMask.gVector = CIVector(x: -0.10, y: -0.10, z: -0.10, w: 0)
        blueAndCloudMask.bVector = CIVector(x: 1.05, y: 1.05, z: 1.05, w: 0)
        blueAndCloudMask.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        blueAndCloudMask.biasVector = CIVector(x: -0.08, y: -0.08, z: -0.08, w: 0)
        guard let chroma = blueAndCloudMask.outputImage else { return nil }

        let clamp = CIFilter.colorClamp()
        clamp.inputImage = chroma
        clamp.minComponents = CIVector(x: 0, y: 0, z: 0, w: 0)
        clamp.maxComponents = CIVector(x: 1, y: 1, z: 1, w: 1)
        guard let clampedChroma = clamp.outputImage else { return nil }

        let upperFrame = CIFilter.linearGradient()
        upperFrame.point0 = CGPoint(x: extent.midX, y: extent.minY + extent.height * 0.28)
        upperFrame.point1 = CGPoint(x: extent.midX, y: extent.minY + extent.height * 0.66)
        upperFrame.color0 = CIColor(red: 0, green: 0, blue: 0, alpha: 1)
        upperFrame.color1 = CIColor(red: 1, green: 1, blue: 1, alpha: 1)
        guard let upperMask = upperFrame.outputImage?.cropped(to: extent) else { return nil }

        let multiply = CIFilter.multiplyCompositing()
        multiply.inputImage = clampedChroma
        multiply.backgroundImage = upperMask
        guard let combined = multiply.outputImage?.cropped(to: extent) else { return nil }

        let blur = CIFilter.gaussianBlur()
        blur.inputImage = combined.clampedToExtent()
        blur.radius = Float(max(extent.width, extent.height) * 0.006)
        return blur.outputImage?.cropped(to: extent)
    }

    private func brightenSkin(
        in image: CIImage,
        mask: CIImage,
        strength: Double
    ) -> CIImage? {
        let curve = pow(strength, 1.55)
        let highEnd = pow(strength, 4)
        let maximum = strength >= 0.999
        let controls = CIFilter.colorControls()
        controls.inputImage = image
        controls.brightness = Float(0.005 + 0.045 * curve + 0.010 * highEnd)
        controls.contrast = Float(1 + 0.035 * curve)
        controls.saturation = Float(1 - 0.040 * curve)
        guard let adjusted = controls.outputImage else { return nil }
        return blend(
            adjusted,
            over: image,
            mask: maskWithOpacity(mask, opacity: maximum ? 1 : 0.20 + 0.60 * curve)
        )
    }

    private func reduceBlemishes(
        in image: CIImage,
        extent: CGRect,
        mask: CIImage,
        strength: Double
    ) -> CIImage? {
        let curve = pow(strength, 1.45)
        let highEnd = pow(strength, 4)
        let maximum = strength >= 0.999
        let cleanup = CIFilter.noiseReduction()
        cleanup.inputImage = image
        cleanup.noiseLevel = Float(0.015 + 0.115 * curve + 0.030 * highEnd)
        cleanup.sharpness = Float(0.46 - 0.20 * curve)
        guard let cleaned = cleanup.outputImage?.cropped(to: extent) else { return nil }
        return blend(
            cleaned,
            over: image,
            mask: maskWithOpacity(mask, opacity: maximum ? 1 : 0.08 + 0.62 * curve)
        )
    }

    private func smoothSkin(
        in image: CIImage,
        extent: CGRect,
        faceRect: CGRect,
        mask: CIImage,
        strength: Double
    ) -> CIImage? {
        let curve = pow(strength, 1.5)
        let highEnd = pow(strength, 4)
        let maximum = strength >= 0.999
        let facePixelWidth = faceRect.width * extent.width
        // Keep the blur below the scale of facial contours. A large Gaussian
        // radius softens shadows and highlights together, which reads as a
        // translucent mist even when the mask itself is correct.
        let radiusFactor = maximum
            ? 0.012
            : 0.002 + 0.017 * curve + 0.010 * highEnd
        let radius = min(32, max(1.0, facePixelWidth * radiusFactor))
        let blur = CIFilter.gaussianBlur()
        blur.inputImage = image.clampedToExtent()
        blur.radius = Float(radius)
        guard let blurred = blur.outputImage?.cropped(to: extent),
              let softened = blend(
                blurred,
                over: image,
                mask: maskWithOpacity(
                    mask,
                    // The Max mask already contains the approved absolute
                    // 65% skin / 35% protected-feature blend. Multiplying it
                    // by another opacity made Max weaker than Glam.
                    opacity: maximum ? 1 : min(0.54, 0.06 + 0.58 * curve + 0.28 * highEnd)
                )
              ) else { return nil }

        // Max restores fine detail from the pre-blur image. Sharpening the
        // already blurred result cannot recover pores or local contrast and
        // leaves the face looking veiled.
        let detail = CIFilter.unsharpMask()
        detail.inputImage = maximum ? image : softened
        detail.radius = 1.1
        detail.intensity = Float(maximum ? 0.28 : max(0.08, 0.14 + 0.42 * curve - 0.34 * highEnd))
        guard let detailed = detail.outputImage?.cropped(to: extent) else { return softened }
        return blend(
            detailed,
            over: softened,
            mask: maskWithOpacity(
                mask,
                opacity: maximum ? 0.18 : max(0.10, 0.20 + 0.26 * curve - 0.30 * highEnd)
            )
        )
    }

    private func reshapeFeatures(
        in image: CIImage,
        extent: CGRect,
        faceRect: CGRect,
        faceAnalysis: FaceAnalysis?,
        landmarks: FaceLandmarkGeometry?,
        settings: BeautifySettings
    ) -> CIImage {
        guard let landmarks else { return image }
        let strength = settings.normalizedStrength
        let reshapeStrength = max(0, min(1, (strength - 0.2) / 0.8))
        guard reshapeStrength > 0 else { return image }

        let isNearFrontal = abs(faceAnalysis?.yawEstimate ?? 0) < 0.38
            && (faceAnalysis?.occlusionScore ?? 0) < 0.55
        guard isNearFrontal else { return image }

        let facePixelWidth = faceRect.width * extent.width
        var output = image

        if settings.eyeEnlargementEnabled, landmarks.hasEyes,
           (faceAnalysis?.eyeVisibilityScore ?? 1) >= 0.9 {
            for eye in [landmarks.leftEye, landmarks.rightEye] {
                guard let center = center(of: eye), let bounds = bounds(of: eye) else { continue }
                let radius = max(facePixelWidth * 0.105, bounds.width * extent.width * 0.95)
                output = bump(
                    output,
                    center: coreImagePoint(center, extent: extent),
                    radius: radius,
                    scale: 0.18 * pow(reshapeStrength, 1.2)
                )
            }
        }

        if settings.lipPlumpingEnabled, landmarks.hasLips,
           let center = center(of: landmarks.outerLips),
           let bounds = bounds(of: landmarks.outerLips) {
            let radius = max(facePixelWidth * 0.14, bounds.width * extent.width * 0.72)
            output = bump(
                output,
                center: coreImagePoint(center, extent: extent),
                radius: radius,
                scale: 0.12 * pow(reshapeStrength, 1.25)
            )
        }

        return output
    }

    private func bump(_ image: CIImage, center: CGPoint, radius: CGFloat, scale: Double) -> CIImage {
        let filter = CIFilter.bumpDistortion()
        filter.inputImage = image
        filter.center = center
        filter.radius = Float(radius)
        filter.scale = Float(scale)
        return filter.outputImage?.cropped(to: image.extent) ?? image
    }

    private func skinMask(
        source: CIImage,
        extent: CGRect,
        normalizedTopLeftRect rect: CGRect,
        landmarks: FaceLandmarkGeometry?,
        strength: Double
    ) -> CIImage? {
        let maximumMaskDimension: CGFloat = 1_024
        let maskScale = min(1, maximumMaskDimension / max(extent.width, extent.height))
        let size = CGSize(
            width: max(1, extent.width * maskScale),
            height: max(1, extent.height * maskScale)
        )
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let geometryImage = renderer.image { rendererContext in
            UIColor.black.setFill()
            rendererContext.fill(CGRect(origin: .zero, size: size))

            // Expand the sides progressively so high strengths cover both
            // outer cheeks. Color and detail classification below still keep
            // hair and the background out of the working mask.
            let detectedFace = pixelRect(rect, size: size)
            let sideExpansion = detectedFace.width * (0.01 + 0.055 * pow(strength, 1.7))
            let face = detectedFace.insetBy(
                dx: -sideExpansion,
                dy: detectedFace.height * 0.015
            )
            let treatmentWeights = Self.portraitMaskWeights(strength: strength)
            UIColor(white: CGFloat(treatmentWeights.skin), alpha: 1).setFill()
            let coverage = pow(strength, 1.6)
            UIBezierPath(
                roundedRect: face,
                cornerRadius: face.width * (0.46 - 0.14 * coverage)
            ).fill()

            if let landmarks {
                // Levels 1–4 leave protected features untouched. Max applies
                // the approved absolute 35% treatment to eyes, eyebrows,
                // nostrils, and lips while surrounding skin receives 65%.
                let isMaximum = treatmentWeights.protected > 0
                let levelFiveTransition = pow(strength, 12)
                UIColor(white: CGFloat(treatmentWeights.protected), alpha: 1).setFill()
                for (eye, eyebrow) in [
                    (landmarks.leftEye, landmarks.leftEyebrow),
                    (landmarks.rightEye, landmarks.rightEyebrow),
                ] {
                    // Preserve the established Levels 1–4 eye mask exactly;
                    // add Vision's eyebrow geometry only for Max.
                    let featurePoints = isMaximum ? eye + eyebrow : eye
                    if let featureRect = bounds(of: featurePoints),
                       let eyeRect = bounds(of: eye) {
                        let pixels = pixelRect(featureRect, size: size)
                        let eyePixels = pixelRect(eyeRect, size: size)
                        rendererContext.cgContext.fillEllipse(in: pixels.insetBy(
                            dx: -eyePixels.width * (0.78 + 0.30 * levelFiveTransition),
                            dy: -eyePixels.height * (1.55 + 0.35 * levelFiveTransition)
                        ))
                    }
                }
                if let noseRect = bounds(of: landmarks.nose) {
                    let pixels = pixelRect(noseRect, size: size)
                    let nostrilSize = CGSize(
                        width: pixels.width * 0.38,
                        height: pixels.height * 0.27
                    )
                    for x in [pixels.minX + pixels.width * 0.12, pixels.minX + pixels.width * 0.50] {
                        rendererContext.cgContext.fillEllipse(in: CGRect(
                            x: x,
                            y: pixels.minY + pixels.height * 0.71,
                            width: nostrilSize.width,
                            height: nostrilSize.height
                        ))
                    }
                }
                if let lipRect = bounds(of: landmarks.outerLips) {
                    let pixels = pixelRect(lipRect, size: size)
                    rendererContext.cgContext.fillEllipse(in: pixels.insetBy(
                        dx: -pixels.width * 0.38,
                        dy: -pixels.height * 0.88
                    ))
                }
            }
        }

        guard let geometryCG = geometryImage.cgImage else { return nil }
        let geometryMask = CIImage(cgImage: geometryCG).transformed(
            by: CGAffineTransform(translationX: 0, y: size.height).scaledBy(x: 1, y: -1)
        )
        let fullSizeGeometryMask = maskScale < 1
            ? geometryMask.transformed(
                by: CGAffineTransform(scaleX: 1 / maskScale, y: 1 / maskScale)
            )
            : geometryMask
        guard let sourceCG = context.createCGImage(source.cropped(to: extent), from: extent) else {
            return fullSizeGeometryMask
        }

        let width = max(1, Int(size.width.rounded()))
        let height = max(1, Int(size.height.rounded()))
        let rowBytes = width * 4
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue
            | CGImageAlphaInfo.premultipliedLast.rawValue
        var sourcePixels = [UInt8](repeating: 0, count: rowBytes * height)
        var geometryPixels = [UInt8](repeating: 0, count: rowBytes * height)

        func drawTopLeft(_ cgImage: CGImage, into pixels: inout [UInt8]) -> Bool {
            guard let bitmap = CGContext(
                data: &pixels,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: rowBytes,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            ) else { return false }
            bitmap.interpolationQuality = .high
            bitmap.translateBy(x: 0, y: CGFloat(height))
            bitmap.scaleBy(x: 1, y: -1)
            bitmap.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }

        guard drawTopLeft(sourceCG, into: &sourcePixels),
              drawTopLeft(geometryCG, into: &geometryPixels) else {
            return geometryMask
        }

        func components(at index: Int) -> (y: Double, cb: Double, cr: Double) {
            let offset = index * 4
            let red = Double(sourcePixels[offset]) / 255
            let green = Double(sourcePixels[offset + 1]) / 255
            let blue = Double(sourcePixels[offset + 2]) / 255
            return (
                0.299 * red + 0.587 * green + 0.114 * blue,
                -0.168736 * red - 0.331264 * green + 0.5 * blue + 0.5,
                0.5 * red - 0.418688 * green - 0.081312 * blue + 0.5
            )
        }

        // Estimate the subject's chroma from two upper-cheek patches. Median
        // samples tolerate a blemish or a small facial-hair overlap.
        let face = pixelRect(rect, size: size)
        let sampleRadius = max(2, Int(face.width * 0.055))
        let sampleCenters = [
            CGPoint(x: face.minX + face.width * 0.28, y: face.minY + face.height * 0.57),
            CGPoint(x: face.minX + face.width * 0.72, y: face.minY + face.height * 0.57),
        ]
        var sampleY: [Double] = []
        var sampleCb: [Double] = []
        var sampleCr: [Double] = []
        for center in sampleCenters {
            let minX = max(0, Int(center.x) - sampleRadius)
            let maxX = min(width - 1, Int(center.x) + sampleRadius)
            let minY = max(0, Int(center.y) - sampleRadius)
            let maxY = min(height - 1, Int(center.y) + sampleRadius)
            guard minX <= maxX, minY <= maxY else { continue }
            for y in minY...maxY {
                for x in minX...maxX {
                    let index = y * width + x
                    // Max intentionally paints ordinary skin at 65% opacity.
                    // Testing against the old near-white threshold rejected
                    // every Max cheek sample and forced the fallback mask.
                    guard geometryPixels[index * 4] > 32 else { continue }
                    let value = components(at: index)
                    guard value.y > 0.10 else { continue }
                    sampleY.append(value.y)
                    sampleCb.append(value.cb)
                    sampleCr.append(value.cr)
                }
            }
        }

        func median(_ values: [Double]) -> Double? {
            guard !values.isEmpty else { return nil }
            let sorted = values.sorted()
            return sorted[sorted.count / 2]
        }
        guard let referenceY = median(sampleY),
              let referenceCb = median(sampleCb),
              let referenceCr = median(sampleCr) else {
            return fullSizeGeometryMask
        }

        func smoothstep(_ low: Double, _ high: Double, _ value: Double) -> Double {
            let unit = min(1, max(0, (value - low) / max(0.0001, high - low)))
            return unit * unit * (3 - 2 * unit)
        }

        var classified = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                let index = y * width + x
                let geometry = Double(geometryPixels[index * 4]) / 255
                guard geometry > 0 else { continue }
                let value = components(at: index)
                let coverage = pow(strength, 1.6)
                let chromaDistance = hypot(value.cb - referenceCb, value.cr - referenceCr)
                let skinColor = 1 - smoothstep(
                    0.052 + 0.020 * coverage,
                    0.135 + 0.075 * coverage,
                    chromaDistance
                )
                let shadowProtection = smoothstep(
                    referenceY * (0.32 - 0.10 * coverage),
                    referenceY * (0.62 - 0.14 * coverage),
                    value.y
                )

                let left = components(at: y * width + max(0, x - 1)).y
                let right = components(at: y * width + min(width - 1, x + 1)).y
                let above = components(at: max(0, y - 1) * width + x).y
                let below = components(at: min(height - 1, y + 1) * width + x).y
                let edge = abs(right - left) + abs(below - above)
                let detailProtection = 1 - (0.72 - 0.62 * coverage) * smoothstep(0.025, 0.13, edge)

                // At level 5, guarantee broad coverage through the forehead,
                // eye bridge, under-eye skin, nose, and cheeks. The explicit
                // eye/lip holes above still remain zero in the geometry mask.
                let relativeY = (Double(y) - Double(face.minY)) / max(1, Double(face.height))
                let centralFace = smoothstep(0.08, 0.20, relativeY)
                    * (1 - smoothstep(0.88, 0.98, relativeY))
                let coverageFloor = 0.48 * pow(strength, 6) * centralFace
                let classifiedSkin = skinColor * shadowProtection * detailProtection
                let alpha = geometry * max(classifiedSkin, coverageFloor)
                classified[index] = UInt8((255 * min(1, max(0, alpha))).rounded())
            }
        }

        guard let provider = CGDataProvider(data: Data(classified) as CFData),
              let classifiedCG = CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 8,
                bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
              ) else { return fullSizeGeometryMask }

        var mask = CIImage(cgImage: classifiedCG).transformed(
            by: CGAffineTransform(translationX: 0, y: size.height).scaledBy(x: 1, y: -1)
        )
        if maskScale < 1 {
            mask = mask.transformed(by: CGAffineTransform(scaleX: 1 / maskScale, y: 1 / maskScale))
        }
        let blur = CIFilter.gaussianBlur()
        blur.inputImage = mask.clampedToExtent()
        blur.radius = Float(max(extent.width, extent.height) * (0.0028 + 0.0032 * pow(strength, 1.15)))
        return blur.outputImage?.cropped(to: extent)
    }

    private func maskWithOpacity(_ mask: CIImage, opacity: Double) -> CIImage {
        let amount = CGFloat(min(1, max(0, opacity)))
        let matrix = CIFilter.colorMatrix()
        matrix.inputImage = mask
        matrix.rVector = CIVector(x: amount, y: 0, z: 0, w: 0)
        matrix.gVector = CIVector(x: 0, y: amount, z: 0, w: 0)
        matrix.bVector = CIVector(x: 0, y: 0, z: amount, w: 0)
        return matrix.outputImage ?? mask
    }

    private func blend(_ foreground: CIImage, over background: CIImage, mask: CIImage) -> CIImage? {
        let blend = CIFilter.blendWithMask()
        blend.inputImage = foreground
        blend.backgroundImage = background
        blend.maskImage = mask
        return blend.outputImage
    }

    private func pixelRect(_ rect: CGRect, size: CGSize) -> CGRect {
        CGRect(
            x: rect.minX * size.width,
            y: rect.minY * size.height,
            width: rect.width * size.width,
            height: rect.height * size.height
        )
    }

    private func coreImagePoint(_ point: CGPoint, extent: CGRect) -> CGPoint {
        CGPoint(
            x: extent.minX + point.x * extent.width,
            y: extent.minY + (1 - point.y) * extent.height
        )
    }

    private func center(of points: [CGPoint]) -> CGPoint? {
        guard !points.isEmpty else { return nil }
        let total = points.reduce(CGPoint.zero) {
            CGPoint(x: $0.x + $1.x, y: $0.y + $1.y)
        }
        return CGPoint(x: total.x / CGFloat(points.count), y: total.y / CGFloat(points.count))
    }

    private func bounds(of points: [CGPoint]) -> CGRect? {
        guard let first = points.first else { return nil }
        return points.dropFirst().reduce(CGRect(origin: first, size: .zero)) { partial, point in
            partial.union(CGRect(origin: point, size: .zero))
        }
    }

    private func debugValues(for measurements: Measurements, settings: BeautifySettings) -> [String: Double] {
        let strength = settings.normalizedStrength
        let reshape = max(0, min(1, (strength - 0.2) / 0.8))
        return [
            "level": Double(settings.strength),
            "strength": strength,
            "face_detected": measurements.faceBox == nil ? 0 : 1,
            "person_detected": measurements.personBox == nil ? 0 : 1,
            "open_area_ratio": measurements.skyOrOpenAreaRatio,
            "landscape_color": settings.landscapeColorEnabled && measurements.skyOrOpenAreaRatio >= 0.08 ? strength : 0,
            "landscape_sky": settings.landscapeSkyEnabled && measurements.skyOrOpenAreaRatio >= 0.08 ? strength : 0,
            "landmarks_detected": measurements.faceLandmarks == nil ? 0 : 1,
            "skin_brightening": settings.faceBrightnessEnabled ? strength : 0,
            "skin_smoothing": settings.skinSmoothingEnabled ? strength : 0,
            "blemish_reduction": settings.blemishReductionEnabled ? strength : 0,
            "eye_enlargement": settings.eyeEnlargementEnabled ? reshape : 0,
            "lip_plumping": settings.lipPlumpingEnabled ? reshape : 0
        ]
    }
}

struct DepthBlurEngine {
    private let context = CIContext(options: [.useSoftwareRenderer: false])

    func apply(
        to image: UIImage,
        measurements: Measurements,
        focusPoint: CGPoint? = nil,
        level: Int
    ) -> UIImage {
        let level = max(0, min(5, level))
        let normalizedRect = subjectRect(from: measurements, focusPoint: focusPoint)
        guard level > 0,
              let input = CIImage(image: image),
              let mask = subjectMask(
                input: input,
                extent: input.extent,
                normalizedRect: normalizedRect,
                focusPoint: focusPoint,
                preserveWholeSubject: measurements.personBox != nil || measurements.faceBox != nil,
                level: level
              ) else {
            return image
        }

        // The maximum Gaussian radius is 0.5%, 1%, 2%, 3%, then 4% of the
        // photo's long edge. The radius
        // ramps outward from the focus point instead of flattening the
        // entire background with one uniform blur.
        let radiusRatio: [CGFloat] = [0, 0.005, 0.01, 0.02, 0.03, 0.04]
        let center = focusPoint ?? normalizedRect.map { CGPoint(x: $0.midX, y: $0.midY) } ?? CGPoint(x: 0.5, y: 0.5)
        let blurred = distanceBlurredImage(
            input,
            focusPoint: center,
            maximumRadius: max(input.extent.width, input.extent.height) * radiusRatio[level]
        )

        let blend = CIFilter.blendWithMask()
        blend.inputImage = input
        blend.backgroundImage = blurred
        blend.maskImage = mask
        guard let output = blend.outputImage?.cropped(to: input.extent),
              let cgImage = context.createCGImage(output, from: input.extent) else {
            return image
        }

        return UIImage(cgImage: cgImage, scale: image.scale, orientation: image.imageOrientation)
    }

    private func distanceBlurredImage(
        _ input: CIImage,
        focusPoint: CGPoint,
        maximumRadius: CGFloat
    ) -> CIImage {
        let extent = input.extent
        let focusX = min(1, max(0, focusPoint.x))
        let focusY = min(1, max(0, focusPoint.y))
        let center = CGPoint(
            x: extent.minX + focusX * extent.width,
            y: extent.minY + (1 - focusY) * extent.height
        )
        let corners = [
            CGPoint(x: extent.minX, y: extent.minY), CGPoint(x: extent.maxX, y: extent.minY),
            CGPoint(x: extent.minX, y: extent.maxY), CGPoint(x: extent.maxX, y: extent.maxY)
        ]
        let farthest = corners.map { hypot($0.x - center.x, $0.y - center.y) }.max() ?? 1
        let bands: [(radius: CGFloat, start: CGFloat, end: CGFloat)] = [
            (0.25, 0.02, 0.28), (0.50, 0.24, 0.52),
            (0.75, 0.48, 0.76), (1.00, 0.72, 1.00)
        ]
        var result = input
        for band in bands {
            let blur = CIFilter.gaussianBlur()
            blur.inputImage = input.clampedToExtent()
            blur.radius = Float(maximumRadius * band.radius)
            guard let blurred = blur.outputImage?.cropped(to: extent) else { continue }
            let gradient = CIFilter.radialGradient()
            gradient.center = center
            gradient.radius0 = Float(farthest * band.start)
            gradient.radius1 = Float(farthest * band.end)
            gradient.color0 = CIColor(red: 0, green: 0, blue: 0, alpha: 1)
            gradient.color1 = CIColor(red: 1, green: 1, blue: 1, alpha: 1)
            guard let mask = gradient.outputImage?.cropped(to: extent) else { continue }
            let blend = CIFilter.blendWithMask()
            blend.inputImage = blurred
            blend.backgroundImage = result
            blend.maskImage = mask
            result = blend.outputImage?.cropped(to: extent) ?? result
        }
        return result
    }

    private func subjectRect(from measurements: Measurements, focusPoint: CGPoint?) -> CGRect? {
        let candidates = [measurements.personBox?.rect, measurements.salientObjectBox?.rect, measurements.faceBox?.rect]
            .compactMap { $0 }
        let selected = focusPoint.flatMap { point in
            candidates.first(where: { $0.insetBy(dx: -0.04, dy: -0.04).contains(point) })
        }

        let rect: CGRect
        if let selected {
            rect = selected.insetBy(dx: -selected.width * 0.22, dy: -selected.height * 0.18)
        } else if let person = measurements.personBox?.rect {
            rect = person.insetBy(dx: -person.width * 0.16, dy: -person.height * 0.10)
        } else if let face = measurements.faceBox?.rect {
            rect = CGRect(
                x: face.minX - face.width * 1.1,
                y: face.minY - face.height * 0.45,
                width: face.width * 3.2,
                height: face.height * 4.7
            )
        } else if let focusPoint {
            rect = CGRect(x: focusPoint.x - 0.18, y: focusPoint.y - 0.24, width: 0.36, height: 0.48)
        } else {
            return nil
        }

        let minX = max(0, rect.minX)
        let minY = max(0, rect.minY)
        let maxX = min(1, rect.maxX)
        let maxY = min(1, rect.maxY)
        guard maxX > minX, maxY > minY else { return nil }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    private func subjectMask(
        input: CIImage,
        extent: CGRect,
        normalizedRect: CGRect?,
        focusPoint: CGPoint?,
        preserveWholeSubject: Bool,
        level: Int
    ) -> CIImage? {
        // Foreground segmentation does not need a prior tap or a saliency
        // observation. Generate an upright image from the same CIImage used
        // for the final blend so the Vision mask and photo always align.
        if let cgImage = context.createCGImage(input, from: extent),
           let segmented = segmentedSubjectMask(cgImage: cgImage, extent: extent, focusPoint: focusPoint) {
            return focusedMask(
                segmented,
                extent: extent,
                normalizedRect: normalizedRect,
                focusPoint: focusPoint,
                preserveWholeSubject: preserveWholeSubject,
                level: level
            )
        }

        // Older OS versions and scenes where Vision finds no foreground can
        // still use the focus/analysis rectangle when one is available.
        guard let normalizedRect,
              let fallback = rectangularSubjectMask(extent: extent, normalizedRect: normalizedRect) else {
            return nil
        }
        return focusedMask(
            fallback,
            extent: extent,
            normalizedRect: normalizedRect,
            focusPoint: focusPoint,
            preserveWholeSubject: preserveWholeSubject,
            level: level
        )
    }

    private func segmentedSubjectMask(cgImage: CGImage, extent: CGRect, focusPoint: CGPoint?) -> CIImage? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up)
        do {
            try handler.perform([request])
            guard let observation = request.results?.first,
                  !observation.allInstances.isEmpty else { return nil }
            let instances: IndexSet
            if let focusPoint,
               let instance = instanceIndex(at: focusPoint, in: observation.instanceMask),
               observation.allInstances.contains(instance) {
                instances = IndexSet(integer: instance)
            } else {
                instances = observation.allInstances
            }
            let buffer = try observation.generateScaledMaskForImage(
                forInstances: instances,
                from: handler
            )
            let mask = CIImage(cvPixelBuffer: buffer)
            let sx = extent.width / mask.extent.width
            let sy = extent.height / mask.extent.height
            return mask.transformed(by: CGAffineTransform(scaleX: sx, y: sy)).cropped(to: extent)
        } catch {
            return nil
        }
    }

    private func instanceIndex(at point: CGPoint, in buffer: CVPixelBuffer) -> Int? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let x = Int((point.x * CGFloat(width)).rounded(.down)).clamped(0, width - 1)
        let y = Int((point.y * CGFloat(height)).rounded(.down)).clamped(0, height - 1)
        let row = base.advanced(by: y * CVPixelBufferGetBytesPerRow(buffer))
        switch CVPixelBufferGetPixelFormatType(buffer) {
        case kCVPixelFormatType_OneComponent8:
            let value = Int(row.assumingMemoryBound(to: UInt8.self)[x])
            return value > 0 ? value : nil
        case kCVPixelFormatType_OneComponent16Half:
            let value = Int(row.assumingMemoryBound(to: UInt16.self)[x])
            return value > 0 ? value : nil
        case kCVPixelFormatType_OneComponent32Float:
            let value = Int(row.assumingMemoryBound(to: Float32.self)[x].rounded())
            return value > 0 ? value : nil
        default:
            return nil
        }
    }

    private func focusedMask(
        _ subject: CIImage,
        extent: CGRect,
        normalizedRect: CGRect?,
        focusPoint: CGPoint?,
        preserveWholeSubject: Bool,
        level: Int
    ) -> CIImage? {
        var result = subject

        // At maximum strength, ordinary objects use a thinner focus plane:
        // the tapped/front area stays crisp while the object's rear/top can
        // fall out of focus. People remain fully protected.
        if level >= 5, !preserveWholeSubject, let normalizedRect {
            let focusY = focusPoint?.y ?? normalizedRect.midY
            let fadeStart = max(normalizedRect.minY, focusY - normalizedRect.height * 0.42)
            let fadeEnd = min(normalizedRect.maxY, focusY - normalizedRect.height * 0.10)
            if fadeEnd > fadeStart {
                let gradient = CIFilter.linearGradient()
                gradient.point0 = CGPoint(x: extent.midX, y: extent.height * (1 - fadeStart))
                gradient.point1 = CGPoint(x: extent.midX, y: extent.height * (1 - fadeEnd))
                gradient.color0 = CIColor(red: 0, green: 0, blue: 0, alpha: 1)
                gradient.color1 = CIColor(red: 1, green: 1, blue: 1, alpha: 1)
                if let plane = gradient.outputImage?.cropped(to: extent) {
                    let multiply = CIFilter.multiplyCompositing()
                    multiply.inputImage = result
                    multiply.backgroundImage = plane
                    result = multiply.outputImage?.cropped(to: extent) ?? result
                }
            }
        }

        let soften = CIFilter.gaussianBlur()
        soften.inputImage = result.clampedToExtent()
        soften.radius = Float(max(extent.width, extent.height) * (level >= 4 ? 0.0035 : 0.006))
        return soften.outputImage?.cropped(to: extent)
    }

    private func rectangularSubjectMask(extent: CGRect, normalizedRect: CGRect) -> CIImage? {
        let maximumDimension: CGFloat = 1_024
        let scale = min(1, maximumDimension / max(extent.width, extent.height))
        let size = CGSize(width: max(1, extent.width * scale), height: max(1, extent.height * scale))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let rendered = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let subject = CGRect(
                x: normalizedRect.minX * size.width,
                y: normalizedRect.minY * size.height,
                width: normalizedRect.width * size.width,
                height: normalizedRect.height * size.height
            )
            UIColor.white.setFill()
            UIBezierPath(
                roundedRect: subject,
                cornerRadius: min(subject.width, subject.height) * 0.28
            ).fill()
        }

        guard var mask = CIImage(image: rendered) else { return nil }
        if scale < 1 {
            mask = mask.transformed(by: CGAffineTransform(scaleX: 1 / scale, y: 1 / scale))
        }
        return mask.cropped(to: extent)
    }
}

private extension Int {
    func clamped(_ low: Int, _ high: Int) -> Int { Swift.min(high, Swift.max(low, self)) }
}
