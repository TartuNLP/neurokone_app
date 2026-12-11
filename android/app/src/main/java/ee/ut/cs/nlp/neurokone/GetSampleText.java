package ee.ut.cs.nlp.neurokone;

import android.app.Activity;
import android.content.Intent;
import android.os.Bundle;
import android.speech.tts.TextToSpeech;
import android.util.Log;

public class GetSampleText extends Activity {
    private final String TAG = "TextSample";

    @Override
    public void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        int result = TextToSpeech.LANG_AVAILABLE;
        Intent returnData = new Intent();

        Intent i = getIntent();
        String language = i.getExtras().getString("language");

        Log.d(TAG , "GetSampleText language: " + language);

        if (language.equalsIgnoreCase("et") || language.equalsIgnoreCase("est")) {
            // Says who is speaking: the voice chosen on the engine's screen,
            // which reads a request that names none (proposal D5).
            returnData.putExtra("sampleText",
                    getString(R.string.sample_text, PrefUtil.getTtsVoice(this)));
        } else {
            result = TextToSpeech.LANG_NOT_SUPPORTED;
            returnData.putExtra("sampleText", "");
        }

        setResult(result, returnData);

        finish();
    }
}