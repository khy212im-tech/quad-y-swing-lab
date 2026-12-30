import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
    private let frameQueue = DispatchQueue(label: "com.quady.swinglab.frames", qos: .userInitiated)

    func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
        GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
        let channel = FlutterMethodChannel(
            name: "quad_y/swing_frame",
            binaryMessenger: engineBridge.applicationRegistrar.messenger()
        )
        channel.setMethodCallHandler { [frameQueue] call, result in
            guard call.method == "extractFrame" else {
                result(FlutterMethodNotImplemented)
                return
            }
            guard let args = call.arguments as? [String: Any],
                  let path = args["path"] as? String, !path.isEmpty,
                  let timeMs = args["timeMs"] as? NSNumber, timeMs.int64Value >= 0 else {
                result(FlutterError(code: "invalid_arguments", message: "Expected local video path and nonnegative timestamp.", details: nil))
                return
            }
            frameQueue.async {
                autoreleasepool {
                    do {
                        let asset = AVURLAsset(url: URL(fileURLWithPath: path))
                        let generator = AVAssetImageGenerator(asset: asset)
                        generator.appliesPreferredTrackTransform = true
                        generator.maximumSize = CGSize(width: 1280, height: 1280)
                        generator.requestedTimeToleranceBefore = .zero
                        generator.requestedTimeToleranceAfter = .zero
                        let time = CMTime(value: timeMs.int64Value, timescale: 1000)
                        let image = try generator.copyCGImage(at: time, actualTime: nil)
                        guard let jpeg = UIImage(cgImage: image).jpegData(compressionQuality: 0.92) else {
                            throw NSError(domain: "QuadYSwingFrame", code: 1, userInfo: [NSLocalizedDescriptionKey: "JPEG encoding failed."])
                        }
                        DispatchQueue.main.async { result(FlutterStandardTypedData(bytes: jpeg)) }
                    } catch {
                        DispatchQueue.main.async {
                            result(FlutterError(code: "frame_extraction_failed", message: error.localizedDescription, details: nil))
                        }
                    }
                }
            }
        }
    }
}
