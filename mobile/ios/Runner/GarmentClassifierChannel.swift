import Flutter
import MediaPipeTasksVision
import UIKit

/// Tells whether a camera frame shows clothing, on the device, with
/// MediaPipe's Image Classifier (the bundled `garment_classifier.tflite`,
/// EfficientNet-Lite0 / ImageNet). Build My Wardrobe's live scan uses it to
/// skip uploading frames of walls and floors; the frame never leaves the
/// phone.
///
/// `classify` takes the image as raw RGBA (`rgba`, `width`, `height`) and
/// answers `{labels: [String], scores: [Double]}` — the top categories,
/// best first. Deciding what counts as clothing is the Dart side's job.
///
/// Mirrors `android/.../GarmentClassifierChannel.kt`; same pattern as
/// `PoseDetectorChannel.swift`.
final class GarmentClassifierChannel {
  static let name = "style.zoura.mobile/garment"
  static let model = "assets/models/garment_classifier.tflite"
  static let maxResults = 10

  private let modelPath: String?
  private let queue = DispatchQueue(label: "style.zoura.mobile.garment", qos: .userInitiated)

  /// Loaded on first use, then kept.
  private var classifier: ImageClassifier?

  private init(modelPath: String?) {
    self.modelPath = modelPath
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let key = registrar.lookupKey(forAsset: model)
    let channel = GarmentClassifierChannel(modelPath: Bundle.main.path(forResource: key, ofType: nil))
    let methods = FlutterMethodChannel(name: name, binaryMessenger: registrar.messenger())
    // The handler holds the classifier for the engine's lifetime.
    methods.setMethodCallHandler { call, result in channel.handle(call, result: result) }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "classify" else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard let args = call.arguments as? [String: Any],
      let rgba = args["rgba"] as? FlutterStandardTypedData,
      let width = args["width"] as? Int,
      let height = args["height"] as? Int
    else {
      result(FlutterError(code: "bad_args", message: "rgba, width and height are required", details: nil))
      return
    }
    queue.async {
      do {
        let found = try self.classify(rgba.data, width: width, height: height)
        DispatchQueue.main.async { result(found) }
      } catch {
        DispatchQueue.main.async {
          result(FlutterError(code: "classify_failed", message: error.localizedDescription, details: nil))
        }
      }
    }
  }

  private func makeClassifier() throws -> ImageClassifier {
    if let classifier { return classifier }
    guard let modelPath else { throw GarmentClassifierError.modelMissing }
    let options = ImageClassifierOptions()
    options.baseOptions.modelAssetPath = modelPath
    options.runningMode = .image
    options.maxResults = GarmentClassifierChannel.maxResults
    let made = try ImageClassifier(options: options)
    classifier = made
    return made
  }

  private func classify(_ rgba: Data, width: Int, height: Int) throws -> [String: Any] {
    guard let provider = CGDataProvider(data: rgba as CFData),
      let cgImage = CGImage(
        width: width,
        height: height,
        bitsPerComponent: 8,
        bitsPerPixel: 32,
        bytesPerRow: width * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        provider: provider,
        decode: nil,
        shouldInterpolate: false,
        intent: .defaultIntent
      )
    else { throw GarmentClassifierError.badImage }

    let found = try makeClassifier().classify(image: try MPImage(uiImage: UIImage(cgImage: cgImage)))
    let categories = found.classificationResult.classifications.first?.categories ?? []
    return [
      "labels": categories.map { $0.categoryName ?? "" },
      "scores": categories.map { Double($0.score) },
    ]
  }
}

enum GarmentClassifierError: Error {
  case modelMissing
  case badImage
}
