package ee.ut.cs.nlp.neurokone

import android.content.Intent
import android.os.Build
import android.provider.Settings
import android.speech.tts.TextToSpeech
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec

class MainActivity: FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // The in-app voices use the same text pipeline as the system TTS
        // service (lib/synth/native_text.dart). Never log the text.
        val pipeline = TextPipeline(applicationContext)
        pipeline.warmUp()
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        // Calls run in order on a background task queue and reply from it:
        // the first loads nknorm's lexicons, and replying via the main thread
        // cost a whole frame (~16 ms) per call.
        MethodChannel(messenger, TEXT_CHANNEL, StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue())
            .setMethodCallHandler { call, result ->
                val text = call.argument<String>("text")
                if (call.method != "split" && call.method != "modelInputs") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                if (text == null) {
                    result.error("bad_args", "text is required", null)
                    return@setMethodCallHandler
                }
                // null tells Dart to use its own preprocessor instead.
                val out: List<String>? = try {
                    when {
                        !pipeline.normalising() -> null
                        call.method == "split" -> pipeline.split(text)
                        else -> pipeline.modelInputs(text,
                            (call.argument<Double>("durationScale") ?: 1.0).toFloat())
                    }
                } catch (e: RuntimeException) {
                    null
                }
                result.success(out)
            }
        // Facts about the device the UI adapts to (lib/ui/platform_info.dart).
        MethodChannel(messenger, DEVICE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "sdkInt" -> result.success(Build.VERSION.SDK_INT)
                // The display name of an installed speech engine, or null.
                "engineLabel" -> {
                    val pkg = call.argument<String>("package")
                    val pm = packageManager
                    val label = pm.queryIntentServices(
                        Intent(TextToSpeech.Engine.INTENT_ACTION_TTS_SERVICE), 0)
                        .firstOrNull { it.serviceInfo.packageName == pkg }
                        ?.loadLabel(pm)?.toString()
                    result.success(label)
                }
                // The voice chosen in this app's own engine settings.
                "engineVoice" -> result.success(PrefUtil.getTtsVoice(applicationContext))
                // The guide (lib/ui/guide_page.dart) sets it in its step 3.
                "setEngineVoice" -> {
                    val voice = call.argument<String>("voice")
                    if (voice == null) {
                        result.error("bad_args", "voice is required", null)
                    } else {
                        PrefUtil.setVoice(applicationContext, voice)
                        result.success(null)
                    }
                }
                // The package of the default speech engine, or null.
                "defaultEngine" -> result.success(
                    Settings.Secure.getString(contentResolver, Settings.Secure.TTS_DEFAULT_SYNTH))
                // Whether TalkBack or Select to Speak is on: the guide's last step.
                "screenReaderOn" -> {
                    val on = Settings.Secure.getString(contentResolver,
                        Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES) ?: ""
                    result.success(on.contains("TalkBackService") ||
                        on.contains("SelectToSpeakService"))
                }
                else -> result.notImplemented()
            }
        }
    }

    companion object {
        private const val TEXT_CHANNEL = "ee.ut.cs.nlp.neurokone/text"
        private const val DEVICE_CHANNEL = "ee.ut.cs.nlp.neurokone/device"
    }
}
