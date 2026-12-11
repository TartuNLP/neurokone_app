package ee.ut.cs.nlp.neurokone;

import androidx.annotation.NonNull;

import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;

/*
 * The engine's voice screen, which the gear next to Neurokõne in Android's
 * text-to-speech settings opens. It's drawn by Flutter (engineSettings() in
 * lib/main.dart, lib/ui/engine_page.dart) so it shows the same voices as the
 * app; this class only stores the choice.
 */
public class KonesunteesSeaded extends FlutterActivity {
    private static final String CHANNEL = "ee.ut.cs.nlp.neurokone/engine";

    @NonNull
    @Override
    public String getDartEntrypointFunctionName() {
        return "engineSettings";
    }

    @Override
    public void configureFlutterEngine(@NonNull FlutterEngine flutterEngine) {
        super.configureFlutterEngine(flutterEngine);
        new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), CHANNEL)
                .setMethodCallHandler((call, result) -> {
                    switch (call.method) {
                        // The voice the engine reads with when an app names none.
                        case "voice":
                            result.success(PrefUtil.getTtsVoice(this));
                            break;
                        case "setVoice":
                            String voice = call.argument("voice");
                            if (voice == null) {
                                result.error("bad_args", "voice is required", null);
                                return;
                            }
                            // Read on every request, so it applies from the next one.
                            PrefUtil.setVoice(this, voice);
                            result.success(null);
                            break;
                        default:
                            result.notImplemented();
                    }
                });
    }
}
