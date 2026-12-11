package ee.ut.cs.nlp.neurokone;

import android.util.Log;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

class Encoder {
    private static final String TAG = "encoder";

    private static final List<String> SYMBOLS = new ArrayList<>();
    static {
        SYMBOLS.add("pad");
        SYMBOLS.add("-");
        SYMBOLS.add(" ");
        SYMBOLS.add("!");
        SYMBOLS.add("\"");
        SYMBOLS.add("'");
        SYMBOLS.add(",");
        SYMBOLS.add(".");
        SYMBOLS.add(":");
        SYMBOLS.add(";");
        SYMBOLS.add("?");
        SYMBOLS.add("a");
        SYMBOLS.add("b");
        SYMBOLS.add("c");
        SYMBOLS.add("d");
        SYMBOLS.add("e");
        SYMBOLS.add("f");
        SYMBOLS.add("g");
        SYMBOLS.add("h");
        SYMBOLS.add("i");
        SYMBOLS.add("j");
        SYMBOLS.add("k");
        SYMBOLS.add("l");
        SYMBOLS.add("m");
        SYMBOLS.add("n");
        SYMBOLS.add("o");
        SYMBOLS.add("p");
        SYMBOLS.add("q");
        SYMBOLS.add("r");
        SYMBOLS.add("s");
        SYMBOLS.add("š");
        SYMBOLS.add("t");
        SYMBOLS.add("u");
        SYMBOLS.add("v");
        SYMBOLS.add("w");
        SYMBOLS.add("õ");
        SYMBOLS.add("ä");
        SYMBOLS.add("ö");
        SYMBOLS.add("ü");
        SYMBOLS.add("x");
        SYMBOLS.add("y");
        SYMBOLS.add("z");
        SYMBOLS.add("ž");
        SYMBOLS.add("eos");
    }
    private static final Map<String, Integer> SYMBOL_TO_ID = new HashMap<>();
    private static final int EOS_ID = SYMBOLS.indexOf("eos");

    public Encoder() {
        for (int i = 0; i < SYMBOLS.size(); ++i) {
            SYMBOL_TO_ID.put(SYMBOLS.get(i), i);
        }
    }

    // As in training (TensorFlowTTS EstProcessor.text_to_sequence): symbols
    // outside the table are dropped, and the sequence ends with eos (it had a
    // 0-frame duration; without it the model treats the last real symbol as
    // the end and clips it). Same in text_encoder.dart and Encoder.swift.
    public int[] textToIds(String text) {
        int[] sequence = new int[text.length() + 1];
        int count = 0;
        for (int i = 0; i < text.length(); i++) {
            Integer id = SYMBOL_TO_ID.get(String.valueOf(text.charAt(i)));
            if (id != null) {
                sequence[count++] = id;
            }
        }
        // Never log the text itself (privacy), only how much was dropped.
        if (count < text.length()) {
            Log.d(TAG, "textToIds: dropped " + (text.length() - count) + " unknown symbol(s)");
        }
        if (count == 0) {
            return new int[0];
        }
        sequence[count++] = EOS_ID;
        return Arrays.copyOf(sequence, count);
    }
}
