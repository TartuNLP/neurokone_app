package ee.ut.cs.nlp.neurokone;

import android.util.Log;
import java.util.ArrayList;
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

    // Ends the sequence with eos, as training did (TensorFlowTTS
    // EstProcessor.text_to_sequence; eos had a 0-frame duration). Without it
    // the model treats the last real symbol as the end and clips it. Same in
    // text_encoder.dart and Encoder.swift.
    public int[] textToIds(String text) {
        if (text.isEmpty()) {
            return new int[0];
        }
        int[] sequence = new int[text.length() + 1];
        for (int i = 0; i < text.length(); i++) {
            Integer id = SYMBOL_TO_ID.get(String.valueOf(text.charAt(i)));
            if (id == null) {
                Log.e(TAG, "symbolsToSequence: id is not found for " + text.charAt(i));
            } else {
                sequence[i] = (int) id;
            }
        }
        sequence[text.length()] = EOS_ID;
        return sequence;
    }
}
