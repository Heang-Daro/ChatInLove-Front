import AVFoundation
import AVKit
import CryptoKit
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let mediaCompressChannelName = "com.example.love_in_chat/media_compress"
  private let videoThumbChannelName = "com.example.love_in_chat/video_thumb"
  private let pipChannelName = "com.example.love_in_chat/pip"

  private var pipChannel: FlutterMethodChannel?
  private var isCallActiveForPip = false
  private var isVideoCallForPip = false
  private var isMutedForPip = false
  private var activeCallTitle = "In Love"
  private var activeCallStatus = "Calling…"
  private var pipCoordinatorStorage: Any?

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

    let channel = FlutterMethodChannel(
      name: pipChannelName,
      binaryMessenger: messenger
    )
    pipChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handlePipMethodCall(call, result: result)
    }
  }

  private func handlePipMethodCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "enableCallPip":
      isCallActiveForPip = true
      isVideoCallForPip = (args["isVideo"] as? Bool) ?? true
      if let muted = args["muted"] as? Bool { isMutedForPip = muted }
      if let title = args["title"] as? String, !title.isEmpty { activeCallTitle = title }
      configureVoipAudioSession(isVideo: isVideoCallForPip)
      syncIosPipController()
      result(true)

    case "updatePipState":
      if let isVideo = args["isVideo"] as? Bool { isVideoCallForPip = isVideo }
      if let muted = args["muted"] as? Bool { isMutedForPip = muted }
      if let title = args["title"] as? String, !title.isEmpty { activeCallTitle = title }
      if let status = args["status"] as? String, !status.isEmpty { activeCallStatus = status }
      syncIosPipController()
      result(true)

    case "enterPipNow":
      let isVideo = (args["isVideo"] as? Bool) ?? true
      if let muted = args["muted"] as? Bool { isMutedForPip = muted }
      if let title = args["title"] as? String, !title.isEmpty { activeCallTitle = title }
      isCallActiveForPip = true
      isVideoCallForPip = isVideo
      guard isVideoCallForPip else {
        syncIosPipController()
        result(false)
        return
      }
      configureVoipAudioSession(isVideo: true)
      syncIosPipController()
      if #available(iOS 15.0, *),
         let coordinator = pipCoordinatorStorage as? IosPipCoordinator {
        DispatchQueue.main.async {
          if !coordinator.controller.isPictureInPictureActive {
            coordinator.controller.startPictureInPicture()
          }
        }
        result(true)
      } else {
        result(false)
      }

    case "disableAutoPip":
      isVideoCallForPip = false
      isCallActiveForPip = (args["keepCallActive"] as? Bool) ?? false
      syncIosPipController()
      result(true)

    case "startOngoingCall":
      isCallActiveForPip = true
      if let isVideo = args["isVideo"] as? Bool { isVideoCallForPip = isVideo }
      if let muted = args["muted"] as? Bool { isMutedForPip = muted }
      if let title = args["title"] as? String, !title.isEmpty { activeCallTitle = title }
      if let status = args["status"] as? String, !status.isEmpty { activeCallStatus = status }
      configureVoipAudioSession(isVideo: isVideoCallForPip)
      syncIosPipController()
      result(true)

    case "stopOngoingCall":
      syncIosPipController()
      result(true)

    case "endCallPip":
      isCallActiveForPip = false
      isVideoCallForPip = false
      isMutedForPip = false
      let exitPip = (args["exitPip"] as? Bool) ?? true
      if #available(iOS 15.0, *),
         let coordinator = pipCoordinatorStorage as? IosPipCoordinator {
        coordinator.controller.canStartPictureInPictureAutomaticallyFromInline = false
        if exitPip && coordinator.controller.isPictureInPictureActive {
          coordinator.controller.stopPictureInPicture()
        }
      }
      syncIosPipController()
      result(true)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func configureVoipAudioSession(isVideo: Bool) {
    let session = AVAudioSession.sharedInstance()
    do {
      try session.setCategory(
        .playAndRecord,
        mode: isVideo ? .videoChat : .voiceChat,
        options: [.allowBluetooth, .allowBluetoothA2DP]
      )
      try session.setActive(true)
    } catch {
      // CallKit/WebRTC may already own audio session; ignore benign contention.
    }
  }

  private func activeRootView() -> UIView? {
    if #available(iOS 13.0, *) {
      let keyWindow = UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .flatMap { $0.windows }
        .first { $0.isKeyWindow }
      if let view = keyWindow?.rootViewController?.view {
        return view
      }
    }
    return window?.rootViewController?.view
  }

  private func syncIosPipController() {
    guard #available(iOS 15.0, *),
          AVPictureInPictureController.isPictureInPictureSupported() else {
      return
    }
    DispatchQueue.main.async { [weak self] in
      guard let self = self else { return }
      var coordinator = self.pipCoordinatorStorage as? IosPipCoordinator
      if coordinator == nil, let sourceView = self.activeRootView() {
        coordinator = IosPipCoordinator(
          sourceView: sourceView,
          onModeChanged: { [weak self] inPip in
            self?.pipChannel?.invokeMethod("onPipModeChanged", arguments: inPip)
          },
          onRestoreRequested: { [weak self] in
            self?.pipChannel?.invokeMethod("expandCallFromNotification", arguments: nil)
          }
        )
        self.pipCoordinatorStorage = coordinator
      }
      guard let activeCoordinator = coordinator else { return }
      activeCoordinator.update(
        title: self.activeCallTitle,
        status: self.isMutedForPip ? "Muted · \(self.activeCallStatus)" : self.activeCallStatus,
        isVideo: self.isVideoCallForPip,
        isMuted: self.isMutedForPip
      )
      activeCoordinator.controller.canStartPictureInPictureAutomaticallyFromInline =
        self.isCallActiveForPip && self.isVideoCallForPip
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

@available(iOS 15.0, *)
private final class IosPipCallViewController: AVPictureInPictureVideoCallViewController {
  private let avatarView = UIView()
  private let initialsLabel = UILabel()
  private let nameLabel = UILabel()
  private let statusLabel = UILabel()
  private let pulseDot = UIView()

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = UIColor(red: 0.08, green: 0.09, blue: 0.14, alpha: 1.0)
    preferredContentSize = CGSize(width: 180, height: 240)

    avatarView.translatesAutoresizingMaskIntoConstraints = false
    avatarView.backgroundColor = UIColor(red: 0.91, green: 0.12, blue: 0.39, alpha: 0.28)
    avatarView.layer.cornerRadius = 32
    avatarView.layer.borderWidth = 2
    avatarView.layer.borderColor = UIColor(red: 0.91, green: 0.12, blue: 0.39, alpha: 0.9).cgColor

    initialsLabel.translatesAutoresizingMaskIntoConstraints = false
    initialsLabel.textColor = .white
    initialsLabel.font = UIFont.systemFont(ofSize: 22, weight: .bold)
    initialsLabel.textAlignment = .center
    avatarView.addSubview(initialsLabel)

    pulseDot.translatesAutoresizingMaskIntoConstraints = false
    pulseDot.backgroundColor = UIColor(red: 0.11, green: 0.73, blue: 0.33, alpha: 1.0)
    pulseDot.layer.cornerRadius = 4

    statusLabel.translatesAutoresizingMaskIntoConstraints = false
    statusLabel.textColor = .white
    statusLabel.font = UIFont.systemFont(ofSize: 11, weight: .semibold)

    let statusRow = UIStackView(arrangedSubviews: [pulseDot, statusLabel])
    statusRow.translatesAutoresizingMaskIntoConstraints = false
    statusRow.axis = .horizontal
    statusRow.spacing = 6
    statusRow.alignment = .center

    nameLabel.translatesAutoresizingMaskIntoConstraints = false
    nameLabel.textColor = .white
    nameLabel.font = UIFont.systemFont(ofSize: 13, weight: .bold)
    nameLabel.textAlignment = .center
    nameLabel.numberOfLines = 1

    view.addSubview(statusRow)
    view.addSubview(avatarView)
    view.addSubview(nameLabel)

    NSLayoutConstraint.activate([
      statusRow.topAnchor.constraint(equalTo: view.topAnchor, constant: 14),
      statusRow.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      pulseDot.widthAnchor.constraint(equalToConstant: 8),
      pulseDot.heightAnchor.constraint(equalToConstant: 8),

      avatarView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      avatarView.centerYAnchor.constraint(equalTo: view.centerYAnchor),
      avatarView.widthAnchor.constraint(equalToConstant: 64),
      avatarView.heightAnchor.constraint(equalToConstant: 64),
      initialsLabel.centerXAnchor.constraint(equalTo: avatarView.centerXAnchor),
      initialsLabel.centerYAnchor.constraint(equalTo: avatarView.centerYAnchor),

      nameLabel.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -14),
      nameLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
      nameLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
    ])
  }

  func update(title: String, status: String, isVideo: Bool, isMuted: Bool) {
    let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
    let firstChar = trimmed.first.map { String($0).uppercased() } ?? "L"
    initialsLabel.text = firstChar
    nameLabel.text = trimmed.isEmpty ? "In Love" : trimmed
    statusLabel.text = status
    pulseDot.backgroundColor = isMuted
      ? UIColor.systemRed
      : (isVideo ? UIColor(red: 0.11, green: 0.73, blue: 0.33, alpha: 1.0) : UIColor.systemBlue)
  }
}

@available(iOS 15.0, *)
private final class IosPipCoordinator: NSObject, AVPictureInPictureControllerDelegate {
  let contentVC = IosPipCallViewController()
  let controller: AVPictureInPictureController
  private let onModeChanged: (Bool) -> Void
  private let onRestoreRequested: () -> Void

  init(
    sourceView: UIView,
    onModeChanged: @escaping (Bool) -> Void,
    onRestoreRequested: @escaping () -> Void
  ) {
    let source = AVPictureInPictureController.ContentSource(
      activeVideoCallSourceView: sourceView,
      contentViewController: contentVC
    )
    self.controller = AVPictureInPictureController(contentSource: source)
    self.onModeChanged = onModeChanged
    self.onRestoreRequested = onRestoreRequested
    super.init()
    self.controller.delegate = self
  }

  func update(title: String, status: String, isVideo: Bool, isMuted: Bool) {
    contentVC.update(title: title, status: status, isVideo: isVideo, isMuted: isMuted)
  }

  func pictureInPictureControllerWillStartPictureInPicture(
    _ pictureInPictureController: AVPictureInPictureController
  ) {
    onModeChanged(true)
  }

  func pictureInPictureControllerDidStopPictureInPicture(
    _ pictureInPictureController: AVPictureInPictureController
  ) {
    onModeChanged(false)
  }

  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    failedToStartPictureInPictureWithError error: Error
  ) {
    onModeChanged(false)
  }

  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler:
      @escaping (Bool) -> Void
  ) {
    onModeChanged(false)
    onRestoreRequested()
    completionHandler(true)
  }
}
