import Flutter
import Photos
import UIKit
import AVFoundation

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, AVSpeechSynthesizerDelegate {
  private let speech = AVSpeechSynthesizer()
  private var speechResult: FlutterResult?

  func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
    let result = speechResult
    speechResult = nil
    result?(nil)
  }

  func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
    let result = speechResult
    speechResult = nil
    result?(FlutterError(code: "tts_cancelled", message: "朗读已停止", details: nil))
  }
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let updates = FlutterMethodChannel(name: "app.smartphoto/update",
      binaryMessenger: engineBridge.applicationRegistrar.messenger())
    updates.setMethodCallHandler { call, result in
      guard call.method == "version" else { result(FlutterMethodNotImplemented); return }
      result(["version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""])
    }
    speech.delegate = self
    NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification,
      object: nil, queue: .main) { [weak self] _ in
      self?.speech.stopSpeaking(at: .immediate)
    }
    let tts = FlutterMethodChannel(
      name: "app.smartphoto/tts",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    tts.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      if call.method == "stop" {
        self.speech.stopSpeaking(at: .immediate)
        result(nil)
      } else if call.method == "speak", let text = call.arguments as? String {
        guard self.speechResult == nil else {
          result(FlutterError(code: "tts_busy", message: "正在朗读", details: nil))
          return
        }
        guard let voice = AVSpeechSynthesisVoice(language: "zh-CN") else {
          result(FlutterError(code: "tts_language", message: "未安装中文语音", details: nil))
          return
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        self.speechResult = result
        self.speech.speak(utterance)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    let gallery = FlutterMethodChannel(
      name: "app.smartphoto/gallery",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    gallery.setMethodCallHandler { call, result in
      if call.method == "startupPermission" {
        if PHPhotoLibrary.authorizationStatus(for: .readWrite) == .notDetermined {
          PHPhotoLibrary.requestAuthorization(for: .readWrite) { _ in
            DispatchQueue.main.async { result(nil) }
          }
        } else {
          result(nil)
        }
        return
      }
      guard call.method == "save" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let path = call.arguments as? String else {
        result(FlutterError(code: "gallery_save", message: "Missing photo path", details: nil))
        return
      }
      PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
        guard status == .authorized || status == .limited else {
          DispatchQueue.main.async {
            result(FlutterError(code: "gallery_permission", message: nil, details: nil))
          }
          return
        }
        PHPhotoLibrary.shared().performChanges({
          let request = PHAssetCreationRequest.forAsset()
          request.addResource(with: .photo, fileURL: URL(fileURLWithPath: path), options: nil)
        }) { success, error in
          DispatchQueue.main.async {
            if success {
              result(nil)
            } else {
              result(FlutterError(code: "gallery_save", message: error?.localizedDescription, details: nil))
            }
          }
        }
      }
    }
  }
}
