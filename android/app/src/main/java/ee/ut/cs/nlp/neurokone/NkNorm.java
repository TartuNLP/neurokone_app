package ee.ut.cs.nlp.neurokone;

import android.content.Context;
import android.content.pm.PackageManager;
import android.os.SystemClock;
import android.util.Log;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;

/*
 * Estonian text normalisation from the native nknorm library (native/): a
 * C++ port of TartuNLP's tts_preprocess_et on the Vabamorf morphology
 * engine — the preprocessing the FastSpeech2 training transcripts went
 * through. Numbers, dates, units and abbreviations become words that agree
 * with their context ("5 sõbraga" -> "viie sõbraga").
 *
 * One instance per process: Vabamorf has process-global state, and the TTS
 * service and the Flutter UI run in the same process. Thread-safe; the
 * library serialises calls internally.
 *
 * Privacy: never log the text passed through here.
 */
final class NkNorm {
    private static final String TAG = "NkNorm";

    /** Spell out ?! and mark capitals (tts_preprocess_et's accessibility option). */
    static final int ACCESSIBILITY = 1;
    /** Also apply the training-data text steps: the result is ready for the Encoder. */
    static final int MODEL_TEXT = 2;
    /** split(): never end a sentence inside "{...}" (text passed to the model verbatim). */
    static final int KEEP_BRACES = 4;

    // Vabamorf lexicons, packaged as APK assets from native/vabamorf/dct.
    private static final String LEXICON = "et.dct";
    private static final String DISAMBIGUATOR = "et3.dct";

    private static NkNorm sInstance;
    private static boolean sUnavailable;

    private final long mHandle;

    private NkNorm(long handle) {
        mHandle = handle;
    }

    /*
     * The process-wide normaliser, loading it on first use (~0.5 s, ~20 MB),
     * or null when it can't be loaded; callers then fall back to the
     * rule-based Preprocessor. A failure is not retried.
     */
    static synchronized NkNorm get(Context context) {
        if (sInstance != null || sUnavailable) {
            return sInstance;
        }
        long start = SystemClock.elapsedRealtime();
        try {
            System.loadLibrary("nknorm");
            File dir = installLexicons(context.getApplicationContext());
            long handle = nativeOpen(new File(dir, LEXICON).getPath(),
                    new File(dir, DISAMBIGUATOR).getPath());
            sInstance = new NkNorm(handle);
            Log.i(TAG, "nknorm " + nativeVersion() + " loaded in "
                    + (SystemClock.elapsedRealtime() - start) + " ms");
        } catch (Throwable t) {
            // UnsatisfiedLinkError, IOException, IllegalStateException from nk_open.
            sUnavailable = true;
            Log.e(TAG, "nknorm unavailable, falling back to the rule-based preprocessor: " + t);
        }
        return sInstance;
    }

    /*
     * Normalises one sentence; null when the library rejects it (it fails
     * exactly where the Python reference raises) so the caller can fall back.
     */
    String normalize(String sentence, int flags) {
        try {
            byte[] out = nativeNormalize(mHandle, sentence.getBytes(StandardCharsets.UTF_8), flags);
            return out == null ? null : new String(out, StandardCharsets.UTF_8);
        } catch (IllegalStateException e) {
            // The library's messages never contain the input text.
            Log.w(TAG, "nknorm could not normalise a sentence: " + e.getMessage());
            return null;
        }
    }

    /*
     * Splits text into sentences as EstNLTK does (the segmentation the
     * training transcripts were normalised in): no break after "dr.", "nt.",
     * initials, ordinals or dates. The sentences cover the whole text, without
     * surrounding whitespace. Null when the library rejects the text (where
     * EstNLTK raises), so the caller can fall back.
     */
    List<String> split(String text, int flags) {
        byte[] out;
        try {
            out = nativeSplit(mHandle, text.getBytes(StandardCharsets.UTF_8), flags);
        } catch (IllegalStateException e) {
            // The library's messages never contain the input text.
            Log.w(TAG, "nknorm could not split a text: " + e.getMessage());
            return null;
        }
        if (out == null) {
            return null;
        }
        List<String> sentences = new ArrayList<>();
        int start = 0;
        for (int i = 0; i < out.length; i++) {
            if (out[i] == 0) {
                sentences.add(new String(out, start, i - start, StandardCharsets.UTF_8));
                start = i + 1;
            }
        }
        return sentences;
    }

    /*
     * Vabamorf opens its lexicons by path, so they are copied out of the APK
     * once per installed version (lastUpdateTime changes on every install or
     * update). no_backup: they're reproducible and 11 MB.
     */
    private static File installLexicons(Context context)
            throws IOException, PackageManager.NameNotFoundException {
        File dir = new File(context.getNoBackupFilesDir(), "nknorm");
        File stampFile = new File(dir, "installed");
        String stamp = Long.toString(context.getPackageManager()
                .getPackageInfo(context.getPackageName(), 0).lastUpdateTime);
        if (stampFile.isFile() && new File(dir, LEXICON).isFile()
                && new File(dir, DISAMBIGUATOR).isFile()
                && stamp.equals(readString(stampFile))) {
            return dir;
        }
        if (!dir.isDirectory() && !dir.mkdirs()) {
            throw new IOException("cannot create " + dir);
        }
        stampFile.delete();
        for (String name : new String[] {LEXICON, DISAMBIGUATOR}) {
            File tmp = new File(dir, name + ".tmp");
            try (InputStream in = context.getAssets().open(name);
                 OutputStream out = new FileOutputStream(tmp)) {
                copy(in, out);
            }
            File dst = new File(dir, name);
            if (!tmp.renameTo(dst)) {
                throw new IOException("cannot install " + dst);
            }
        }
        try (OutputStream out = new FileOutputStream(stampFile)) {
            out.write(stamp.getBytes(StandardCharsets.UTF_8));
        }
        Log.i(TAG, "Installed the nknorm lexicons in " + dir);
        return dir;
    }

    private static void copy(InputStream in, OutputStream out) throws IOException {
        byte[] buf = new byte[64 * 1024];
        int n;
        while ((n = in.read(buf)) > 0) {
            out.write(buf, 0, n);
        }
    }

    // java.nio.file needs API 26; minSdk is 24.
    private static String readString(File file) throws IOException {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        try (InputStream in = new FileInputStream(file)) {
            copy(in, out);
        }
        return new String(out.toByteArray(), StandardCharsets.UTF_8);
    }

    // The handle is never closed: the normaliser lives as long as the process.
    private static native long nativeOpen(String lexiconPath, String disambiguatorPath);

    private static native byte[] nativeNormalize(long handle, byte[] utf8, int flags);

    private static native byte[] nativeSplit(long handle, byte[] utf8, int flags);

    private static native String nativeVersion();
}
