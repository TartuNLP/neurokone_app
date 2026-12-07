package ee.ut.cs.nlp.neurokone;

import android.util.Log;

import org.tensorflow.lite.DataType;
import org.tensorflow.lite.Interpreter;
import org.tensorflow.lite.support.tensorbuffer.TensorBuffer;

import java.nio.ByteBuffer;
import java.nio.FloatBuffer;
import java.util.Arrays;

public class VocoderModel {
    private static final String TAG = "Vocoder";
    private static final int MEL_BINS = 80;
    private static final int SAMPLES_PER_FRAME = 256;
    // Context windows, as in apple/Shared/Synthesizer.swift and
    // tools/models/common.py vocode_chunked: memory stays that of one
    // 160-frame window however long the clause is (vocoding a clause whole
    // grew the process by ~6 MB per character), and the audio equals
    // vocoding the whole mel at once.
    private static final int WINDOW_FRAMES = 160;
    // Context dropped at each inner window edge (> HiFi-GAN's ±12 frames).
    private static final int CONTEXT_FRAMES = 16;

    private final Interpreter model;
    private int allocatedFrames = -1;

    /* [model] is the mapped .tflite file (ModelAssets.load). */
    public VocoderModel(ByteBuffer model) {
        // XNNPACK (default-on since TFLite 2.9) cannot re-prepare some
        // partitions after resizeInput on dynamic-shape models.
        Interpreter.Options options = new Interpreter.Options().setUseXNNPACK(false);
        this.model = new Interpreter(model, options);
    }

    /*
     * Vocodes a mel spectrogram ([frames][80], row-major). Overlapping
     * 160-frame windows each keep only the frames at least 16 frames from
     * their inner edges; the first starts at frame 0 and the last ends at the
     * mel's end, so every kept frame has the context it has in one-shot
     * vocoding. A mel of up to one window runs as it is.
     */
    public synchronized float[] getAudio(float[] mel) {
        int frames = mel.length / MEL_BINS;
        if (frames == 0) {
            return new float[0];
        }
        if (frames <= WINDOW_FRAMES) {
            return run(mel, frames);
        }
        float[] audio = new float[frames * SAMPLES_PER_FRAME];
        int kept = 0;
        while (kept < frames) {
            int start = Math.min(Math.max(kept - CONTEXT_FRAMES, 0), frames - WINDOW_FRAMES);
            int end = start + WINDOW_FRAMES;
            int keepEnd = end == frames ? end : end - CONTEXT_FRAMES;
            float[] window = run(Arrays.copyOfRange(mel, start * MEL_BINS, end * MEL_BINS), WINDOW_FRAMES);
            System.arraycopy(window, (kept - start) * SAMPLES_PER_FRAME,
                    audio, kept * SAMPLES_PER_FRAME, (keepEnd - kept) * SAMPLES_PER_FRAME);
            kept = keepEnd;
        }
        return audio;
    }

    private float[] run(float[] mel, int frames) {
        int[] shape = {1, frames, MEL_BINS};
        // Resize only when the length changes: windows reuse one allocation.
        if (frames != allocatedFrames) {
            this.model.resizeInput(0, shape);
            this.model.allocateTensors();
            allocatedFrames = frames;
        }
        TensorBuffer input = TensorBuffer.createFixedSize(shape, DataType.FLOAT32);
        input.loadArray(mel);
        FloatBuffer outputBuffer = FloatBuffer.allocate(frames * SAMPLES_PER_FRAME);
        this.model.run(input.getBuffer(), outputBuffer);
        if (outputBuffer.position() != frames * SAMPLES_PER_FRAME) {
            Log.w(TAG, "Vocoder returned " + outputBuffer.position() + " samples for " + frames + " frames");
        }
        float[] audio = new float[outputBuffer.position()];
        outputBuffer.rewind();
        outputBuffer.get(audio);
        return audio;
    }
}
