import AVFoundation
import CryptoKit
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let mediaCompressChannelName = "com.example.love_in_chat/media_compress"
  private let videoThumbChannelName = "com.example.love_in_chat/video_thumb"

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let messenger = engineBridge.applicationRegistrar.messenger()

    FlutterMethodChannel(
      name: mediaCompressChannelName,
      binaryMessenger: messenger
    ).setMethodCallHandler { [weak self] call, result in
      guard call.method == "compressVideo",
            let args = call.arguments as? [String: Any],
            let inputPath = args["inputPath"] as? String,
            let outputPath = args["outputPath"] as? String else {
        result(FlutterMethodNotImplemented)
        return
      }
      self?.compressVideo(inputPath: inputPath, outputPath: outputPath, result: result)
    }

    FlutterMethodChannel(
      name: videoThumbChannelName,
      binaryMessenger: messenger
    ).setMethodCallHandler { call, result in
      guard call.method == "getVideoThumbnail",
            let args = call.arguments as? [String: Any] else {
        result(FlutterMethodNotImplemented)
        return
      }
      let filePath = args["filePath"] as? String
      guard let localPath = filePath, !localPath.isEmpty else {
        result(nil)
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        let thumbData = AppDelegate.extractLocalVideoThumbnail(filePath: localPath)
        DispatchQueue.main.async { result(thumbData) }
      }
    }
  }

  private func compressVideo(
    inputPath: String,
    outputPath: String,
    result: @escaping FlutterResult
  ) {
    let inputURL = URL(fileURLWithPath: inputPath)
    let outputURL = URL(fileURLWithPath: outputPath)
    try? FileManager.default.removeItem(at: outputURL)
    let asset = AVURLAsset(url: inputURL)
    guard let session = AVAssetExportSession(
      asset: asset,
      presetName: AVAssetExportPreset1280x720
    ) else {
      result(FlutterError(
        code: "VIDEO_COMPRESS_FAILED",
        message: "Unable to create AVAssetExportSession",
        details: nil
      ))
      return
    }
    session.outputURL = outputURL
    session.outputFileType = .mp4
    session.shouldOptimizeForNetworkUse = true
    // Strip metadata/GPS atoms from exported MP4.
    session.metadata = []
    session.exportAsynchronously {
      DispatchQueue.main.async {
        if session.status == .completed {
          result(outputPath)
        } else {
          try? FileManager.default.removeItem(at: outputURL)
          result(FlutterError(
            code: "VIDEO_COMPRESS_FAILED",
            message: session.error?.localizedDescription ?? "iOS video compression failed",
            details: nil
          ))
        }
      }
    }
  }

  private static func extractLocalVideoThumbnail(filePath: String) -> [String: Any]? {
    let url = URL(fileURLWithPath: filePath)
    let asset = AVURLAsset(url: url)
    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    generator.maximumSize = CGSize(width: 640, height: 640)
    do {
      let cgImage = try generator.copyCGImage(at: .zero, actualTime: nil)
      let uiImage = UIImage(cgImage: cgImage)
      guard let data = uiImage.jpegData(compressionQuality: 0.82) else { return nil }
      let digest = SHA256.hash(data: Data(filePath.utf8))
        .map { String(format: "%02x", $0) }
        .joined()
        .prefix(24)
      let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        .appendingPathComponent("video_thumbs", isDirectory: true)
      try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
      let thumbURL = cacheDir.appendingPathComponent("\(digest).jpg")
      try data.write(to: thumbURL, options: .atomic)
      let durationMs = Int(CMTimeGetSeconds(asset.duration) * 1000.0)
      return ["path": thumbURL.path, "durationMs": max(0, durationMs)]
    } catch {
      return nil
    }
  }
}
