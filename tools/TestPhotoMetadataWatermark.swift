import ImageIO
import UIKit

// Compile alongside PhotoMetadata.swift with the iOS Simulator SDK, then run
// the executable with xcrun simctl spawn booted.
@main
struct TestPhotoMetadataWatermark {
  static func main() throws {
    let data = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 32)).image { ctx in
      UIColor.red.setFill()
      ctx.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
    }.jpegData(compressionQuality: 0.95)!
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: root) }
    let path = root.appendingPathComponent("original.jpg").path
    let copy = root.appendingPathComponent("copy.jpg").path
    let edit = root.appendingPathComponent("edit.jpg").path
    let marker =
      "DALI2-eyJ2IjoyLCJvd25lciI6InRlc3RPd25lcjEyMzQ1NiIsInBob3RvIjoidGVzdFBob3RvMTIzNDU2In0"
    func read(_ path: String) throws -> [String: Any] {
      PhotoMetadata.read(
        try PhotoMetadata.properties(data: Data(contentsOf: URL(fileURLWithPath: path))))
    }
    for diagnostics in [false, true] {
      try data.write(to: URL(fileURLWithPath: path))
      try data.write(to: URL(fileURLWithPath: copy))
      var payload = ["hiddenWatermark": marker]
      if diagnostics {
        payload["schema"] = "dali.capture-debug.v1"
        payload["instructionShown"] = "Move left"
      }
      let json = String(
        decoding: try JSONSerialization.data(withJSONObject: payload), as: UTF8.self)
      try PhotoMetadata.capture(path: path, at: Date(), debug: json)
      try PhotoMetadata.copy(from: path, to: copy, captureEffectsApplied: true)
      let original = try read(path)
      let processed = try read(copy)
      precondition(
        original["hiddenWatermark"] as? String == marker
          && processed["hiddenWatermark"] as? String == marker)
      precondition(
        (original["debug"] != nil) == diagnostics && (processed["debug"] != nil) == diagnostics)
      if diagnostics {
        precondition((processed["debug"] as? String)?.contains("captureEffectsApplied") == true)
      }
      try PhotoMetadata.edit(from: copy, to: edit, metadata: ["hiddenWatermark": ""])
      let edited = try read(edit)
      precondition(edited["hiddenWatermark"] == nil && (edited["debug"] != nil) == diagnostics)
      try FileManager.default.removeItem(atPath: edit)
    }
    print("PASS: identity and optional diagnostics survive capture/copy/removal independently")
  }
}
