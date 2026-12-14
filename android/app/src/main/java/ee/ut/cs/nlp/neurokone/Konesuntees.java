package ee.ut.cs.nlp.neurokone;

import android.media.AudioFormat;
import android.os.Process;
import android.speech.tts.SynthesisCallback;
import android.speech.tts.SynthesisRequest;
import android.speech.tts.TextToSpeech;
import android.speech.tts.TextToSpeechService;
import android.speech.tts.Voice;
import android.text.TextUtils;
import android.util.Log;
import java.io.ByteArrayOutputStream;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.concurrent.atomic.AtomicBoolean;
import org.tensorflow.lite.support.tensorbuffer.TensorBuffer;

public class Konesuntees extends TextToSpeechService {
    private final String TAG = "Kõnesüntees";
    /*
     * This is the sampling rate of our output audio. This engine outputs
     * audio at 22.05kHz 16bits per sample PCM audio.
     */
    private static final int SAMPLING_RATE_HZ = 22050;
    private final int audioFormat = AudioFormat.ENCODING_PCM_16BIT;
    private final static ByteOrder byteOrder = ByteOrder.LITTLE_ENDIAN;

    private volatile String[] mCurrentLanguage = null;
    private volatile boolean mStopRequested = false;

    private boolean isInit = false;
    private TextPipeline mText;
    private final Encoder mEncoder = new Encoder();
    private FastSpeechModel mModule;
    private VocoderModel vocModule;
    private final List<String> voices = Arrays.asList("Mari", "Tambet", "Liivika", "Kalev", "Külli", "Meelis", "Albert", "Indrek", "Vesta", "Peeter");

    /*
     * The voices other apps see (Android's voice API), in the same speaker
     * order: et-ee-x-mari-local and so on. One more, et-EE-language, is the
     * voice chosen on the engine's own screen; it's what apps get when they
     * only ask for Estonian. setLanguage pins the voice name it gets back, so
     * a named voice there would keep TalkBack on the old speaker after the
     * choice changes.
     */
    private static final List<String> VOICE_NAMES = Arrays.asList(
            "et-ee-x-mari-local", "et-ee-x-tambet-local", "et-ee-x-liivika-local",
            "et-ee-x-kalev-local", "et-ee-x-kylli-local", "et-ee-x-meelis-local",
            "et-ee-x-albert-local", "et-ee-x-indrek-local", "et-ee-x-vesta-local",
            "et-ee-x-peeter-local");
    private static final String DEFAULT_VOICE = "et-EE-language";
    private static final Locale ESTONIA = new Locale("et", "EE");
    
    private final float modelMax = 2.0f;  // the app's top speed too (SpeedControl.max)
    private final float systemMax = 6f;
    private final float modelMin = 0.5f;
    private final float systemMin = 0.1f;

    @Override
    public void onCreate() {
        super.onCreate();
        mText = new TextPipeline(this);
        // nknorm's lexicons load in the background, alongside the models.
        mText.warmUp();
        // We load the default language when we start up. This isn't strictly
        // required though, it can always be loaded lazily on the first call to
        // onLoadLanguage or onSynthesizeText. This a tradeoff between memory usage
        // and the latency of the first call.
        onLoadLanguage("est", "est", "");
    }

    @Override
    public void onDestroy() {
        super.onDestroy();
    }

    @Override
    protected String[] onGetLanguage() {
        // Note that mCurrentLanguage is volatile because this can be called from
        // multiple threads.
        return mCurrentLanguage;
    }

    @Override
    public List<Voice> onGetVoices() {
        List<Voice> list = new ArrayList<>();
        list.add(voice(DEFAULT_VOICE));
        for (String name : VOICE_NAMES) {
            list.add(voice(name));
        }
        return list;
    }

    // Offline, and normal quality: it ranks our voices among themselves only.
    private static Voice voice(String name) {
        return new Voice(name, ESTONIA, Voice.QUALITY_NORMAL, Voice.LATENCY_NORMAL,
                false, new HashSet<String>());
    }

    @Override
    public String onGetDefaultVoiceNameFor(String lang, String country, String variant) {
        return isEstonian(lang) ? DEFAULT_VOICE : null;
    }

    @Override
    public int onIsValidVoiceName(String voiceName) {
        return DEFAULT_VOICE.equals(voiceName) || VOICE_NAMES.contains(voiceName)
                ? TextToSpeech.SUCCESS : TextToSpeech.ERROR;
    }

    @Override
    public int onLoadVoice(String voiceName) {
        if (onIsValidVoiceName(voiceName) != TextToSpeech.SUCCESS) {
            return TextToSpeech.ERROR;
        }
        return onLoadLanguage("est", "EST", "") == TextToSpeech.LANG_NOT_SUPPORTED
                ? TextToSpeech.ERROR : TextToSpeech.SUCCESS;
    }

    /*
     * The speaker for a request: the voice it names, or else the one chosen
     * on the engine's screen.
     */
    private int speakerFor(SynthesisRequest request) {
        int named = VOICE_NAMES.indexOf(request.getVoiceName());
        if (named >= 0) {
            return named;
        }
        return Math.max(0, voices.indexOf(PrefUtil.getTtsVoice(this)));
    }

    /*
     * Android's speech settings ask for the sample (GetSampleText) once, when
     * the page opens, and keep it. After another voice is chosen on the
     * engine's screen, "Play" would still say "Tere! Mina olen Meelis." in
     * Kalev's voice. A sample from Settings (the system uid) is made to name
     * the voice that reads it; any other text, or caller, is left alone.
     */
    private String sampleFor(SynthesisRequest request, String text, int speakerId) {
        if (request.getCallerUid() != Process.SYSTEM_UID) {
            return text;
        }
        for (String name : voices) {
            if (text.equals(getString(R.string.sample_text, name))) {
                return getString(R.string.sample_text, voices.get(speakerId));
            }
        }
        return text;
    }

    /*
     * The synthesizer speaks only Estonian, but apps may ask for it with any
     * or no country: Locale("et") arrives as ("est", ""). Rejecting those sent
     * such apps to another engine. Estonia is the exact match. The framework
     * passes ISO 639-2 codes; the two-letter ones are accepted too.
     */
    private static boolean isEstonian(String lang) {
        return "est".equalsIgnoreCase(lang) || "et".equalsIgnoreCase(lang);
    }

    @Override
    protected int onIsLanguageAvailable(String lang, String country, String variant) {
        if (!isEstonian(lang)) {
            return TextToSpeech.LANG_NOT_SUPPORTED;
        }
        if ("EST".equalsIgnoreCase(country) || "EE".equalsIgnoreCase(country)) {
            return TextToSpeech.LANG_COUNTRY_AVAILABLE;
        }
        return TextToSpeech.LANG_AVAILABLE;
    }

    /*
     * Note that this method is synchronized, as is onSynthesizeText because
     * onLoadLanguage can be called from multiple threads (while onSynthesizeText
     * is always called from a single thread only).
     */
    @Override
    protected synchronized int onLoadLanguage(String lang, String country, String variant) {
        final int isLanguageAvailable = onIsLanguageAvailable(lang, country, variant);
        if (isLanguageAvailable == TextToSpeech.LANG_NOT_SUPPORTED) {
            return isLanguageAvailable;
        }
        // Estonian is the only language, so once the models are in, any
        // accepted request can return early.
        if (isInit && mCurrentLanguage != null) {
            return isLanguageAvailable;
        }
        if (!isInit) {
            // Both models must load. Tracking them separately matters: a partial
            // load used to leave isInit=true with a null mModule, and because
            // mCurrentLanguage was set regardless, every later onLoadLanguage
            // returned early — so the engine never retried and every request
            // died with an NPE in onSynthesizeText.
            boolean synthLoaded = false;
            boolean vocLoaded = false;
            try {
                mModule = new FastSpeechModel(ModelAssets.load(this, ModelAssets.SYNTH));
                synthLoaded = true;
                Log.i(TAG, "Loaded Fastspeech2 model");
            } catch (Exception error) {
                mModule = null;
                Log.e(TAG, "Error loading synth model for : " + lang + ", error: " + error);
            }
            try {
                vocModule = new VocoderModel(ModelAssets.load(this, ModelAssets.VOCODER));
                vocLoaded = true;
                Log.i(TAG, "Loaded Vocoder model");
            } catch (Exception error) {
                vocModule = null;
                Log.e(TAG, "Error loading vocoder model for : " + lang + ", error: " + error);
            }
            isInit = synthLoaded && vocLoaded;
            if (!isInit) {
                // Leave mCurrentLanguage unset so the next call retries the load
                // instead of returning early on a half-initialised engine.
                Log.e(TAG, "Model loading incomplete (synth=" + synthLoaded + ", vocoder=" + vocLoaded + ")");
                return TextToSpeech.LANG_NOT_SUPPORTED;
            }
        }
        mCurrentLanguage = new String[] { "est", "EST", "" };
        return isLanguageAvailable;
    }
    
    @Override
    protected void onStop() {
        this.mStopRequested = true;
    }

    float normalizeSpeed(int speechRate) {
        float rate = (float) speechRate / 100;
        if (rate == 1.0) {
            return rate;
        } else if (rate < this.systemMin) {
            return this.modelMin;
        } else if (rate < 1) {
            return this.modelMin + ((rate-this.systemMin) / (1-this.systemMin)) * (1-this.modelMin);
        } else if (rate < this.systemMax) {
            return 1 + ((rate-1) / (this.systemMax-1)) * (this.modelMax-1);
        } else return this.modelMax;
    }

    @Override
    protected synchronized void onSynthesizeText(SynthesisRequest request,
            SynthesisCallback callback) {
        this.mStopRequested = false;
        if (request == null) return;
        // Note that we call onLoadLanguage here since there is no guarantee
        // that there would have been a prior call to this function.
        int load = onLoadLanguage(request.getLanguage(), request.getCountry(),
                request.getVariant());
        // We might get requests for a language we don't support - in which case
        // we error out early before wasting too much time.
        if (load == TextToSpeech.LANG_NOT_SUPPORTED) {
            callback.error();
            return;
        }
        String text = request.getCharSequenceText().toString();

        if (TextUtils.isEmpty(text)) {
            callback.done();
            return;
        }
        // At this point, we have loaded the language we need for synthesis and
        // it is guaranteed that we support it so we proceed with synthesis.
        // We denote that we are ready to start sending audio across to the
        // framework. We use a fixed sampling rate (22.05khz), and send data across
        // in 16bit PCM mono.
        callback.start(SAMPLING_RATE_HZ, audioFormat, 1);

        if (this.mStopRequested) {
            callback.done();
            return;
        }

        // Defensive: never dereference a model the load step failed to build.
        // Reporting an error lets the framework fall back to another engine
        // instead of the service crashing on the synthesis thread.
        if (!isInit || mModule == null || vocModule == null) {
            Log.e(TAG, "Synthesis requested before the models finished loading.");
            callback.error();
            return;
        }

        int speakerId = speakerFor(request);
        text = sampleFor(request, text, speakerId);
        mModule.setVoice(speakerId);
        Log.i(TAG, "Initial speed:" + request.getSpeechRate());
        float speed = normalizeSpeed(request.getSpeechRate());
        mModule.setSpeed(speed);
        float pitch = (float) request.getPitch() / 100;
        mModule.setPitch(pitch);
        // Never log synthesis text content: requests arrive from other apps (privacy).
        Log.i(TAG, "TTS request parameters: TextLength(" + text.length() + "), Voice(" + speakerId + "), Speed(" + speed + "), Pitch(" + pitch + ")");

        // It is crucial to call either of callback.error() or callback.done() to ensure
        // that audio / other resources are released as soon as possible.
        // FastSpeechModel feeds 1 / speed as the duration multiplier.
        if (!generateAudio(text, 1f / speed, callback)) {
            callback.error();
            return;
        }

        callback.done();
    }

    /*
     * Clauses are synthesized on a small worker pool and streamed to the
     * framework strictly in order. The previous design started one thread per
     * clause and serialised playback with wait()/notify() on a shared
     * counter; notify() wakes an arbitrary waiter, so whenever clauses finished
     * out of order (they contend for the same model locks) the wrong thread was
     * woken, re-waited, and the right one was never signalled again. join()
     * then blocked forever, onSynthesizeText never returned and the whole
     * TTS service (and with it TalkBack) hung until the process was killed —
     * about every other time for a nine-clause paragraph.
     *
     * Returns false only on a synthesis failure; a stop request ends the
     * request early but is not an error.
     */
    private boolean generateAudio(String text, float durationScale, SynthesisCallback cb) {
        final List<String> sentences = mText.split(text);
        Log.d(TAG, "Split into " + sentences.size() + " sentences.");
        // Two workers are enough: FastSpeech2 and the vocoder are each
        // synchronized, so one clause is vocoded while the next one runs
        // through FastSpeech2. More threads only pile up clause buffers.
        final AtomicBoolean cancelled = new AtomicBoolean(false);
        final ExecutorService pool = Executors.newFixedThreadPool(2);
        final List<Future<byte[]>> clips = new ArrayList<>();
        for (final String sentence : sentences) {
            clips.add(pool.submit(() -> synthesizeSentence(sentence, durationScale, cancelled)));
        }
        pool.shutdown();
        try {
            for (Future<byte[]> clip : clips) {
                byte[] audio;
                // Poll so a stop request is honoured while a clause is still
                // being synthesized instead of after the whole paragraph.
                while (true) {
                    if (this.mStopRequested) {
                        return true;
                    }
                    try {
                        audio = clip.get(100, TimeUnit.MILLISECONDS);
                        break;
                    } catch (TimeoutException ignored) {
                        // keep waiting
                    }
                }
                if (!sendAudio(audio, cb)) {
                    return !this.mStopRequested;
                }
            }
        } catch (ExecutionException e) {
            Log.e(TAG, "Synthesis failed: " + e.getCause());
            return false;
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            return false;
        } finally {
            // Whatever is still queued belongs to this request only; drop it so
            // it can't delay the next one.
            cancelled.set(true);
            pool.shutdownNow();
        }
        return true;
    }

    // One unit of TextPipeline.split(): normalised, then synthesized clause by
    // clause when it is too long for one inference; the clips are joined.
    private byte[] synthesizeSentence(String sentence, float durationScale, AtomicBoolean cancelled) {
        if (cancelled.get() || this.mStopRequested) {
            return new byte[0];
        }
        List<String> inputs = mText.modelInputs(sentence, durationScale);
        if (inputs.size() == 1) {
            return synthesizeClause(inputs.get(0), cancelled);
        }
        ByteArrayOutputStream audio = new ByteArrayOutputStream();
        for (String input : inputs) {
            byte[] clip = synthesizeClause(input, cancelled);
            audio.write(clip, 0, clip.length);
        }
        return audio.toByteArray();
    }

    // input is model-ready text (TextPipeline.modelInputs).
    private byte[] synthesizeClause(String input, AtomicBoolean cancelled) {
        if (cancelled.get() || this.mStopRequested) {
            return new byte[0];
        }
        int[] inputIds = mEncoder.textToIds(input);
        if (inputIds.length == 0) {
            return new byte[0];
        }
        TensorBuffer spectrogram = mModule.getMelSpectrogram(inputIds);
        float[] outputArray = vocModule.getAudio(spectrogram.getFloatArray());

        byte[] audio = new byte[2 * outputArray.length];
        ByteBuffer buffer = ByteBuffer.wrap(audio).order(byteOrder);
        for (float v : outputArray) {
            buffer.putShort((short) Math.round(32768 * v));
        }
        return audio;
    }

    // Streams one clip to the framework in getMaxBufferSize() slices. Returns
    // false once the framework refuses data (it does so after a stop).
    private boolean sendAudio(byte[] audio, SynthesisCallback cb) {
        final int maxBufferSize = cb.getMaxBufferSize();
        int offset = 0;
        while (offset < audio.length) {
            int bytesToWrite = Math.min(maxBufferSize, audio.length - offset);
            if (cb.audioAvailable(audio, offset, bytesToWrite) != TextToSpeech.SUCCESS) {
                Log.d(TAG, "Framework refused audio at byte " + offset + " of " + audio.length);
                return false;
            }
            offset += bytesToWrite;
        }
        return true;
    }
}
