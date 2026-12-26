import Foundation
import AppKit
import AVFoundation

// The static result must show the title, success symbol, full result code and
// copy instructions above the bottom safe area. No animations are expected.
let asset = AVURLAsset(url: URL(fileURLWithPath: CommandLine.arguments[1]))
let frames = AVAssetImageGenerator(asset: asset)
frames.appliesPreferredTrackTransform = true
frames.maximumSize = CGSize(width: 340, height: 760)
for percentage in [20, 80] {
    var actual = CMTime.zero
    let time = CMTimeMultiplyByRatio(asset.duration, multiplier: Int32(percentage), divisor: 100)
    guard let image = try? frames.copyCGImage(at: time, actualTime: &actual),
          let jpeg = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.74]) else {
        print("Video sample unavailable. Check still frames.")
        continue
    }
    print("CI_FRAME_\(percentage)_\(actual.seconds) " + jpeg.base64EncodedString())
}
