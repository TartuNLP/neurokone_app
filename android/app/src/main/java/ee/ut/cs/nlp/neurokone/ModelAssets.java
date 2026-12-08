package ee.ut.cs.nlp.neurokone;

import android.content.Context;
import android.content.res.AssetFileDescriptor;
import android.util.Log;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileNotFoundException;
import java.io.IOException;
import java.io.InputStream;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.channels.FileChannel;

/*
 * The models ship inside the APK as Flutter assets, stored uncompressed
 * (noCompress("tflite") in build.gradle.kts), so the engine maps them
 * straight from the installed package. It works from the first request after
 * install, without the app ever being opened, and keeps no second copy.
 */
final class ModelAssets {
    private static final String TAG = "ModelAssets";

    static final String SYNTH = "flutter_assets/assets/fastspeech2-est.tflite";
    static final String VOCODER = "flutter_assets/assets/hifigan-est.v2.tflite";

    // Where earlier app versions copied the models on their first launch.
    private static final String[] OLD_COPIES = {
            "fastspeech2-est.tflite", "hifigan-est.v2.tflite" };

    private ModelAssets() {}

    /* The model as a read-only buffer for LiteRT's Interpreter. */
    static ByteBuffer load(Context context, String asset) throws IOException {
        try (AssetFileDescriptor fd = context.getAssets().openFd(asset);
             FileInputStream in = new FileInputStream(fd.getFileDescriptor());
             FileChannel channel = in.getChannel()) {
            // The mapping stays valid after the channel is closed.
            return channel.map(FileChannel.MapMode.READ_ONLY,
                    fd.getStartOffset(), fd.getDeclaredLength());
        } catch (FileNotFoundException compressed) {
            // openFd refuses a compressed asset. Shouldn't happen, but a
            // repackaged APK could compress it: read it into memory instead.
            Log.w(TAG, asset + " is compressed in the APK; reading it into memory.");
            try (InputStream in = context.getAssets().open(asset)) {
                ByteArrayOutputStream bytes = new ByteArrayOutputStream();
                byte[] chunk = new byte[1 << 16];
                for (int n; (n = in.read(chunk)) > 0; ) {
                    bytes.write(chunk, 0, n);
                }
                ByteBuffer buffer = ByteBuffer.allocateDirect(bytes.size())
                        .order(ByteOrder.nativeOrder());
                buffer.put(bytes.toByteArray());
                buffer.rewind();
                return buffer;
            }
        }
    }

    /* Whether both models are in the package. */
    static boolean present(Context context) {
        for (String asset : new String[] { SYNTH, VOCODER }) {
            try (InputStream in = context.getAssets().open(asset)) {
                // Opened: it's there.
            } catch (IOException e) {
                Log.w(TAG, "Missing model " + asset + ": " + e);
                return false;
            }
        }
        return true;
    }

    /* Frees the 20 MB the old first-launch copy took. */
    static void deleteOldCopies(Context context) {
        for (String name : OLD_COPIES) {
            File old = new File(context.getFilesDir(), name);
            if (old.exists() && !old.delete()) {
                Log.w(TAG, "Couldn't delete the old copy " + old);
            }
        }
    }
}
