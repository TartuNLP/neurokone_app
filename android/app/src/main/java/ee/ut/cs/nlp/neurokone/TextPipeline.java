package ee.ut.cs.nlp.neurokone;

import android.content.Context;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/*
 * Request text -> FastSpeech2 input, shared by the system TTS service and
 * the app's in-app synthesis (MainActivity's method channel).
 *
 * With nknorm (NkNorm) text is split into sentences as EstNLTK splits it
 * and every sentence is normalised whole, so numbers and abbreviations agree
 * with their context, exactly as the training transcripts were, and only
 * then split into clauses when it is too long for one inference
 * (clauseLimit). Without it (library or lexicons failed to load) this keeps
 * the older behaviour: SentProcessor splits sentences into clauses first,
 * each run through the rule-based Preprocessor.
 *
 * Privacy: never log the text passed through here.
 */
final class TextPipeline {
    /*
     * Clause bound at the normal speaking rate. Memory no longer sets it:
     * every platform vocodes in 160-frame context windows (VocoderModel), so
     * the Android process peaked at ~+275 MB for 60-1100-character input on
     * the API 35 emulator, and the iOS extension under 75 MB (2026-12-07).
     * FastSpeech2's positional tables do: 2048 symbols and 2048 mel frames
     * per inference, at up to ~4.7 frames per character, so 400 characters
     * stay under ~1900 frames. Slower speech makes more frames per character,
     * so the bound shrinks with the rate. Same bound as TextPipeline.swift.
     */
    static final int CLAUSE_CHARS_AT_NORMAL_RATE = 400;

    /* durationScale: the model's duration multiplier (1 / speed rate). */
    static int clauseLimit(float durationScale) {
        float scale = durationScale > 0 ? durationScale : 1f;
        return Math.max(40, Math.min(1500, Math.round(CLAUSE_CHARS_AT_NORMAL_RATE / scale)));
    }

    // "{...}" passes its content to the model verbatim, as in Preprocessor.
    private static final Pattern CURLY = Pattern.compile("(.*?)\\{(.+?)\\}(.*)", Pattern.DOTALL);
    private static final Pattern CYRILLIC = Pattern.compile("[\\u0400-\\u04FF]");
    // Clause cut points in model text: after , ; or : (the mark stays with
    // the left clause, so the pause survives the cut), else before a
    // conjunction or dash.
    private static final Pattern PAUSE = Pattern.compile("[,;:]\"? ");
    private static final Pattern CONJUNCTION = Pattern.compile(" (?=(?:ja|ning|ega|ehk|või|-) )");
    private static final Pattern SENTENCE_END = Pattern.compile("[.!?]\"?$");
    private static final Pattern TRAILING_PAUSE = Pattern.compile("[\\s,;:-]+$");

    private final Context mContext;
    private final SentProcessor mSentProcessor = new SentProcessor();
    private final Preprocessor mPreprocessor = new Preprocessor();

    TextPipeline(Context context) {
        mContext = context.getApplicationContext();
    }

    /* Loads nknorm off the calling thread so the first request needn't wait for it. */
    void warmUp() {
        new Thread(() -> NkNorm.get(mContext), "nknorm-load").start();
    }

    /* Whether nknorm is in use (false: the rule-based fallback). Blocks while it loads. */
    boolean normalising() {
        return NkNorm.get(mContext) != null;
    }

    /*
     * Splits a request into the units modelInputs() takes: with nknorm the
     * sentences EstNLTK finds (keeping "{...}" whole), else SentProcessor's.
     * A single character keeps SentProcessor's handling (TalkBack reading by
     * character).
     */
    List<String> split(String text) {
        NkNorm nk = NkNorm.get(mContext);
        if (nk != null && text.length() != 1) {
            List<String> sentences = nk.split(text, NkNorm.KEEP_BRACES);
            if (sentences != null) {
                return sentences;
            }
        }
        return mSentProcessor.splitSentences(text, nk == null);
    }

    /*
     * Model-ready text for one unit from split(), one string per inference.
     * durationScale: the model's duration multiplier (1 / speed rate).
     */
    List<String> modelInputs(String unit, float durationScale) {
        NkNorm nk = NkNorm.get(mContext);
        if (nk == null) {
            // Old path: the unit is already a clause.
            return Collections.singletonList(mPreprocessor.preprocess(unit));
        }
        // Single characters (TalkBack reading by character) keep the letter
        // names of the old preprocessor.
        String trimmed = unit.trim();
        String text = trimmed.length() == 1
                ? mPreprocessor.preprocess(trimmed)
                : endSentence(normalise(nk, unit));
        if (text == null) {
            text = mPreprocessor.preprocess(unit);
        }
        return clauses(text, clauseLimit(durationScale));
    }

    // Training sentences end in . ! or ?; so did the old preprocessor's output.
    private static String endSentence(String text) {
        if (text == null || text.isEmpty()) {
            return text;
        }
        String t = TRAILING_PAUSE.matcher(text).replaceFirst("");
        if (t.isEmpty()) {
            return "";
        }
        return SENTENCE_END.matcher(t).find() ? t : t + ".";
    }

    /* Null if nknorm rejects any part; "" when there is nothing to say. */
    private String normalise(NkNorm nk, String sentence) {
        StringBuilder out = new StringBuilder();
        String rest = sentence;
        while (!rest.isEmpty()) {
            Matcher m = CURLY.matcher(rest);
            boolean curly = m.matches();
            String plain = curly ? m.group(1) : rest;
            if (!plain.trim().isEmpty()) {
                String normalised = nk.normalize(transliterate(plain), NkNorm.MODEL_TEXT);
                if (normalised == null) {
                    return null;
                }
                append(out, normalised);
            }
            if (!curly) {
                break;
            }
            append(out, m.group(2));
            rest = m.group(3);
        }
        return out.toString();
    }

    // Russian is read with Estonian letters, as the old preprocessor did;
    // tts_preprocess_et (and the model's alphabet) would drop it.
    private static String transliterate(String text) {
        if (!CYRILLIC.matcher(text).find()) {
            return text;
        }
        try {
            return RuProcessor.transcribe(text);
        } catch (RuntimeException e) {
            return text;
        }
    }

    private static void append(StringBuilder out, String part) {
        String p = part.trim();
        if (p.isEmpty()) {
            return;
        }
        if (out.length() > 0) {
            out.append(' ');
        }
        out.append(p);
    }

    /* Splits text longer than limit with as few cuts as possible. */
    static List<String> clauses(String text, int limit) {
        String rest = text.trim();
        if (rest.isEmpty()) {
            return Collections.emptyList();
        }
        List<String> parts = new ArrayList<>();
        while (rest.length() > limit) {
            int cut = lastCut(rest, limit);
            parts.add(rest.substring(0, cut).trim());
            rest = rest.substring(cut).trim();
        }
        if (!rest.isEmpty()) {
            parts.add(rest);
        }
        return parts;
    }

    // Where to end the first clause: the last pause mark that leaves at most
    // limit characters, else the last conjunction, else the last space, each
    // only if the clause keeps at least a third of the limit; failing that the
    // first of them that exists at all, and a hard cut only inside a word
    // longer than the limit.
    private static int lastCut(String text, int limit) {
        int pause = 0;
        Matcher m = PAUSE.matcher(text);
        while (m.find() && m.end() <= limit + 1) {
            pause = m.end();
        }
        int conjunction = 0;
        m = CONJUNCTION.matcher(text);
        while (m.find() && m.start() <= limit) {
            conjunction = m.start();
        }
        int space = Math.max(0, text.lastIndexOf(' ', limit));
        int[] candidates = {pause, conjunction, space};
        for (int c : candidates) {
            if (c >= limit / 3) {
                return c;
            }
        }
        for (int c : candidates) {
            if (c > 0) {
                return c;
            }
        }
        return limit;
    }
}
