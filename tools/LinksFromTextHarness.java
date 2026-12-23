import java.io.File;
import java.io.IOException;
import java.lang.reflect.Method;
import java.net.URI;
import java.net.URL;
import java.net.URLClassLoader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Set;
import java.util.regex.Pattern;
import javax.tools.ToolProvider;

/**
 * This script will run AndroidUtils.getLinksFromText on some sample texts, and print what it finds. No device needed.
 * Run it from the root of the repository (requires JDK 17+, and internet to download Android's Patterns class):
 * <pre>
 *     java tools/LinksFromTextHarness.java
 * </pre>
 * To test another version of AndroidUtils, for example the one from master, pass the file as parameter:
 * <pre>
 *     git show master:app/src/main/java/com/trianguloy/urlchecker/utilities/methods/AndroidUtils.java > /tmp/old.java
 *     java tools/LinksFromTextHarness.java /tmp/old.java
 * </pre>
 * Note: this only tests the extraction. When nothing is found in a shared text, the app uses the whole text instead.
 * Note: this uses the regex engine of the JDK, Android uses ICU. They are similar, but not identical.
 */
public class LinksFromTextHarness {

    /* ------------------- settings ------------------- */

    static final String ANDROID_UTILS = "app/src/main/java/com/trianguloy/urlchecker/utilities/methods/AndroidUtils.java";

    static final String PATTERNS_URL = "https://raw.githubusercontent.com/aosp-mirror/platform_frameworks_base/android-14.0.0_r1/core/java/android/util/Patterns.java";

    /** text -> links that should be found */
    static final Map<String, Set<String>> SAMPLES = new LinkedHashMap<>();

    static {
        // links from issue #640
        sample("redreader://reddit.com", "redreader://reddit.com");
        sample("mailto:example@domain.com", "mailto:example@domain.com");
        var duo = "duotrustedendpoints://duo.com/trusted_ep?authkey=REDACTED&akey=REDACTED&pkey=REDACTED&tma_flow=true&txid=00000000-0000-0000-0000-000000000000&app_redirect_url=&collect_cert=False&certs_url=http%3A%2F%2Finvalid&ts=0";
        sample(duo, duo);
        sample("redreader://rr_oauth_redir?state=Texas&code=REDACTED#_", "redreader://rr_oauth_redir?state=Texas&code=REDACTED#_");

        // other schemes
        sample("open redreader://reddit.com/r/android now", "redreader://reddit.com/r/android");
        sample("See redreader://reddit.com.", "redreader://reddit.com");
        sample("(redreader://reddit.com)", "redreader://reddit.com");
        sample("<a href=\"app://example.com/a\">link</a>", "app://example.com/a");
        sample("Write to mailto:me@example.com?subject=Hi, thanks", "mailto:me@example.com?subject=Hi");
        sample("MAILTO:me@example.com", "MAILTO:me@example.com");
        sample("ftp://example.com/file.txt", "ftp://example.com/file.txt");
        sample("my-app+x.y://example.com", "my-app+x.y://example.com");
        sample("app://example.com/?url=https://example.org/a", "app://example.com/?url=https://example.org/a");
        sample("app://example.com and https://example.org", "app://example.com", "https://example.org");

        // web links
        sample("https://example.com", "https://example.com");
        sample("HTTPS://Example.com/A", "HTTPS://Example.com/A");
        sample("example.com/path", "example.com/path");
        sample("See https://example.com/a?b=c#d.", "https://example.com/a?b=c#d");
        sample("(https://example.com/a)", "https://example.com/a");
        sample("http://example.com:8080/a", "http://example.com:8080/a");
        sample("http://user:pass@example.com/", "http://user:pass@example.com/");
        sample("https://example.com/?url=https://example.org/a", "https://example.com/?url=https://example.org/a");
        sample("https://example.com https://example.org", "https://example.com", "https://example.org");

        // web links glued to the previous text
        sample("some titlehttps://example.com", "https://example.com");
        sample("title:https://example.com/a", "https://example.com/a");
        sample("this.https://example.com/a", "https://example.com/a");

        // IPv6
        sample("http://[::1]:8080/a", "http://[::1]:8080/a");

        // no links
        sample("just some text");
        sample("");
    }

    static void sample(String text, String... links) {
        SAMPLES.put(text, Set.of(links));
    }

    /* ------------------- run ------------------- */

    public static void main(String[] args) throws Exception {
        var getLinksFromText = load(Path.of(args.length > 0 ? args[0] : ANDROID_UTILS));

        var wrong = 0;
        for (var sample : SAMPLES.entrySet()) {
            var found = getLinksFromText.invoke(null, sample.getKey());
            var ok = sample.getValue().equals(found);
            if (!ok) wrong++;

            System.out.println((ok ? "ok    " : "WRONG ") + '"' + sample.getKey() + '"');
            System.out.println("        found    " + found);
            if (!ok) System.out.println("        expected " + sample.getValue());
        }
        System.out.println(SAMPLES.size() + " texts, " + wrong + " wrong");
    }

    /**
     * Returns the getLinksFromText method of the given AndroidUtils file.
     * The full file can't be compiled without the Android SDK, so this only takes that method and all the String and Pattern constants.
     */
    static Method load(Path androidUtils) throws Exception {
        var source = Files.readString(androidUtils).replace("\r\n", "\n");
        var extracted = new StringBuilder("import java.util.*; import java.util.regex.*; import android.util.Patterns;\npublic interface Extracted {\n");
        // constants: from the declaration to the first line ending in ';' (and maybe a comment)
        // method: from the declaration to its closing bracket
        var matcher = Pattern.compile("(?ms)^    (?:(?:String|Pattern) \\w+ ?=.*?;[ \\t]*(?://[^\\n]*)?$|static [^\\n]* getLinksFromText\\(.*?^    }$)").matcher(source);
        while (matcher.find()) extracted.append(matcher.group()).append('\n');
        extracted.append("}\n");

        // compile it, together with the real Patterns class
        var folder = Files.createTempDirectory("links");
        try {
            var extractedFile = Files.writeString(folder.resolve("Extracted.java"), extracted);
            var patternsFile = Files.writeString(folder.resolve("Patterns.java"), download(PATTERNS_URL));
            var result = ToolProvider.getSystemJavaCompiler().run(null, null, null,
                    "-nowarn", "-Xlint:-options", "-encoding", "UTF-8", "-d", folder.toString(), extractedFile.toString(), patternsFile.toString());
            if (result != 0) throw new IllegalStateException("Can't compile the code extracted from " + androidUtils);

            var extractedClass = new URLClassLoader(new URL[]{folder.toUri().toURL()}).loadClass("Extracted");
            Class.forName("Extracted", true, extractedClass.getClassLoader()); // initialize before deleting the files
            return extractedClass.getMethod("getLinksFromText", CharSequence.class);
        } finally {
            try (var files = Files.walk(folder)) {
                files.sorted(Comparator.reverseOrder()).map(Path::toFile).forEach(File::delete);
            }
        }
    }

    static String download(String url) throws IOException {
        try (var in = URI.create(url).toURL().openStream()) {
            return new String(in.readAllBytes(), StandardCharsets.UTF_8);
        }
    }
}
