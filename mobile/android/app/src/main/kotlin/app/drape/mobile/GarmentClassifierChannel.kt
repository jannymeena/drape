package app.drape.mobile

import android.content.Context
import android.graphics.Bitmap
import android.os.Handler
import android.os.Looper
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.imageclassifier.ImageClassifier
import io.flutter.FlutterInjector
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.Executors

/**
 * Tells whether a camera frame shows clothing, on the device, with
 * MediaPipe's Image Classifier (the bundled `garment_classifier.tflite`,
 * EfficientNet-Lite0 / ImageNet). Build My Wardrobe's live scan uses it to
 * skip uploading frames of walls and floors; the frame never leaves the phone.
 *
 * `classify` takes the image as raw RGBA (`rgba`, `width`, `height`) and
 * answers `{labels: [String], scores: [Double]}` — the top categories, best
 * first. Deciding what counts as clothing is the Dart side's job.
 *
 * Mirrored on iOS by `ios/Runner/GarmentClassifierChannel.swift`; same pattern
 * as [PoseDetectorChannel].
 */
class GarmentClassifierChannel(
    private val context: Context,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    private val executor = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    /** Loaded on first use, then kept. */
    private var classifier: ImageClassifier? = null

    init {
        MethodChannel(messenger, NAME).setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "classify") {
            result.notImplemented()
            return
        }
        val rgba = call.argument<ByteArray>("rgba")
        val width = call.argument<Int>("width")
        val height = call.argument<Int>("height")
        if (rgba == null || width == null || height == null) {
            result.error("bad_args", "rgba, width and height are required", null)
            return
        }
        executor.execute {
            try {
                val found = classify(rgba, width, height)
                main.post { result.success(found) }
            } catch (e: Exception) {
                main.post { result.error("classify_failed", e.message, null) }
            }
        }
    }

    private fun classifier(): ImageClassifier = classifier ?: run {
        // Read through the AssetManager (Flutter may store assets compressed)
        // into a direct buffer, which is what MediaPipe loads from.
        val key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset(MODEL)
        val bytes = context.assets.open(key).use { it.readBytes() }
        val model = ByteBuffer.allocateDirect(bytes.size).order(ByteOrder.nativeOrder())
        model.put(bytes).rewind()
        val options = ImageClassifier.ImageClassifierOptions.builder()
            .setBaseOptions(BaseOptions.builder().setModelAssetBuffer(model).build())
            .setRunningMode(RunningMode.IMAGE)
            .setMaxResults(MAX_RESULTS)
            .build()
        ImageClassifier.createFromOptions(context, options).also { classifier = it }
    }

    private fun classify(rgba: ByteArray, width: Int, height: Int): Map<String, Any> {
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        bitmap.copyPixelsFromBuffer(ByteBuffer.wrap(rgba))
        val found = classifier().classify(BitmapImageBuilder(bitmap).build())
        bitmap.recycle()
        val categories = found.classificationResult().classifications()
            .firstOrNull()?.categories().orEmpty()
        return mapOf(
            "labels" to categories.map { it.categoryName() },
            "scores" to categories.map { it.score().toDouble() },
        )
    }

    companion object {
        const val NAME = "style.zoura.mobile/garment"
        const val MODEL = "assets/models/garment_classifier.tflite"
        const val MAX_RESULTS = 10
    }
}
