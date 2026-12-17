import UIKit

/// Run from the repository root with a booted iOS simulator:
/// xcrun --sdk iphonesimulator swiftc -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" \
///   -target arm64-apple-ios17.0-simulator \
///   packages/dali_camera_platform/ios/dali_camera_platform/Sources/dali_camera_platform/HiddenWatermark.swift \
///   tools/TestHiddenWatermarkOrientation.swift -o /tmp/test-hidden-watermark-orientation
/// xcrun simctl spawn booted /tmp/test-hidden-watermark-orientation
@main
struct TestHiddenWatermarkOrientation {
    static func main() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let source = UIGraphicsImageRenderer(size: CGSize(width: 160, height: 96), format: format).image { context in
            UIColor.gray.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 160, height: 96))
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 32))
        }
        let orientations: [UIImage.Orientation] = [
            .right, .left, .up, .down, .rightMirrored, .leftMirrored, .upMirrored, .downMirrored
        ]
        for orientation in orientations {
            let image = UIImage(cgImage: source.cgImage!, scale: 1, orientation: orientation)
            let jpeg = image.jpegData(compressionQuality: 0.98)!
            let decoded = UIImage(data: jpeg)!
            let marked = HiddenWatermark.embed(image)
            precondition(marked.imageOrientation == orientation, "Orientation lost: \(orientation.rawValue)")
            precondition(marked.size == image.size, "Displayed dimensions changed")
            let output = HiddenWatermark.embed(data: jpeg)!
            let roundTrip = UIImage(data: output)!
            precondition(roundTrip.imageOrientation == decoded.imageOrientation, "JPEG orientation lost")
            precondition(roundTrip.size == decoded.size, "JPEG displayed dimensions changed")
            precondition(HiddenWatermark.detect(data: output), "Watermark missing after JPEG encoding")
        }
        print("PASS: watermark preserves all eight image/JPEG orientations and remains detectable")
    }
}
