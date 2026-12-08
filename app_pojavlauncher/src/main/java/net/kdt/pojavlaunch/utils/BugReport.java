package net.kdt.pojavlaunch.utils;

import android.content.Context;

import androidx.annotation.Nullable;

import net.kdt.pojavlaunch.Tools;
import net.kdt.pojavlaunch.prefs.LauncherPreferences;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.OutputStreamWriter;
import java.io.RandomAccessFile;
import java.io.Writer;
import java.nio.charset.StandardCharsets;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;
import java.util.regex.Pattern;

/**
 * One text file with what a bug report needs, so that nobody has to find and send several files: which device and which
 * settings, the launcher log, the end of the game log and the crash files. Tokens and passwords are hidden.
 * It is what "Share logs" sends.
 */
public final class BugReport {
    private static final String FILE_NAME = "K-Launcher-report.txt";
    static final int LAUNCHER_LOG_LINES = 150;
    static final int GAME_LOG_LINES = 300;
    static final int CRASH_LINES = 120;
    static final int JVM_CRASH_LINES = 80;
    /** A log can be many megabytes: only the end of it is read */
    static final int MAX_BYTES_READ = 256 * 1024;

    private static final String HIDDEN = "[hidden]";
    /** A value that is already hidden is not matched again (the patterns run one after the other over the same text) */
    private static final String NOT_HIDDEN_YET = "(?!\\[hidden\\])";
    /** What looks like a secret in a log line. The first group (the name) stays, the value is replaced. */
    private static final Pattern[] SECRETS = {
            // --accessToken abc, --accessToken=abc and the list form "--accessToken, abc,"
            Pattern.compile("(--accessToken(?:\\s*[=,]\\s*|\\s+))" + NOT_HIDDEN_YET + "[^\\s,\\]]+", Pattern.CASE_INSENSITIVE),
            // access_token: "abc", refreshToken=abc, "id_token": "abc" ...
            Pattern.compile("((?:access|refresh|id|session|xbl|xsts)[_-]?token\"?\\s*[:=]\\s*\"?)" + NOT_HIDDEN_YET
                    + "[^\\s\",}\\]]+", Pattern.CASE_INSENSITIVE),
            // Authorization headers
            Pattern.compile("((?:Bearer|XBL3\\.0 x=[^;\\s]+;)\\s*)" + NOT_HIDDEN_YET + "[A-Za-z0-9._~+/=-]{12,}",
                    Pattern.CASE_INSENSITIVE),
            // passwords and client secrets
            Pattern.compile("((?:password|passwd|client_secret)\"?\\s*[:=]\\s*\"?)" + NOT_HIDDEN_YET + "[^\\s\",}\\]]+",
                    Pattern.CASE_INSENSITIVE),
    };
    /** A JSON web token (the shape of the tokens of Microsoft and Minecraft services) anywhere in the text */
    private static final Pattern JSON_WEB_TOKEN =
            Pattern.compile("eyJ[A-Za-z0-9_-]{8,}\\.[A-Za-z0-9_-]{8,}\\.[A-Za-z0-9_-]*");

    private BugReport() {}

    /** Makes the report in the game folder and returns it. */
    public static File create(Context context) throws IOException {
        StringBuilder report = new StringBuilder();
        report.append("K-Launcher report, ")
                .append(new SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.ROOT).format(new Date())).append('\n')
                .append("Please send this whole file. Tokens and passwords are hidden.\n");

        String device = LauncherLog.describeDevice(context);
        String pageWarning = LauncherLog.pageSizeWarning(LauncherLog.memoryPageSize());
        section(report, "Device", device + (pageWarning == null ? "" : "\n" + pageWarning));
        section(report, "Settings", describeSettings());

        section(report, "launcher-log.txt (the end)",
                lastLines(readTail(LauncherLog.getLogFile(), MAX_BYTES_READ), LAUNCHER_LOG_LINES));
        section(report, "latestlog.txt (the end of the game log)",
                lastLines(readTail(new File(Tools.DIR_GAME_HOME, "latestlog.txt"), MAX_BYTES_READ), GAME_LOG_LINES));

        File crash = new File(Tools.DIR_GAME_HOME, "latestcrash.txt");
        if (!crash.isFile() && Tools.DIR_DATA != null) crash = new File(Tools.DIR_DATA, "latestcrash.txt");
        section(report, "latestcrash.txt (a crash of the launcher itself)",
                lastLines(readTail(crash, MAX_BYTES_READ), CRASH_LINES));

        File jvmCrash = newestJvmCrashFile();
        if (jvmCrash != null) {
            section(report, jvmCrash.getName() + " (the Java machine crashed)",
                    firstLines(readHead(jvmCrash, MAX_BYTES_READ), JVM_CRASH_LINES));
        }

        File out = new File(Tools.DIR_GAME_HOME, FILE_NAME);
        try (Writer writer = new OutputStreamWriter(new FileOutputStream(out, false), StandardCharsets.UTF_8)) {
            writer.write(report.toString());
        }
        return out;
    }

    private static String describeSettings() {
        return "renderer " + LauncherPreferences.PREF_RENDERER
                + ", RAM for the game " + LauncherPreferences.PREF_RAM_ALLOCATION + " MB"
                + ", default Java " + LauncherPreferences.PREF_DEFAULT_RUNTIME
                + ", resolution scale " + LauncherPreferences.PREF_SCALE_FACTOR;
    }

    /** The newest "hs_err_pid*.log" that the Java machine left in the game folder, or null */
    @Nullable
    private static File newestJvmCrashFile() {
        File newest = null;
        String[] folders = {Tools.DIR_GAME_NEW, Tools.DIR_GAME_HOME};
        for (String folder : folders) {
            if (folder == null) continue;
            File[] files = new File(folder).listFiles((dir, name) -> name.startsWith("hs_err_pid") && name.endsWith(".log"));
            if (files == null) continue;
            for (File file : files) {
                if (newest == null || file.lastModified() > newest.lastModified()) newest = file;
            }
        }
        return newest;
    }

    /**
     * Adds a part of the report. A part that is null (the file does not exist) says so, so that the reader knows
     * that it was looked for.
     */
    static void section(StringBuilder report, String title, @Nullable String body) {
        report.append("\n===== ").append(title).append(" =====\n");
        if (body == null) {
            report.append("(file not found)\n");
        } else if (body.trim().isEmpty()) {
            report.append("(empty)\n");
        } else {
            report.append(maskSecrets(body));
            if (!body.endsWith("\n")) report.append('\n');
        }
    }

    /** Replaces the values of access tokens, bearer tokens, passwords and web tokens with "[hidden]" */
    static String maskSecrets(String text) {
        String masked = text;
        for (Pattern pattern : SECRETS) {
            masked = pattern.matcher(masked).replaceAll("$1" + HIDDEN);
        }
        return JSON_WEB_TOKEN.matcher(masked).replaceAll(HIDDEN);
    }

    /** The last lines of a text (all of it if it is shorter); null stays null */
    @Nullable
    static String lastLines(@Nullable String text, int maxLines) {
        if (text == null) return null;
        if (maxLines <= 0) return "";
        int index = text.length();
        if (index > 0 && text.charAt(index - 1) == '\n') index--; // the last line ends with it
        int newLines = 0;
        while (index > 0) {
            index--;
            if (text.charAt(index) == '\n' && ++newLines == maxLines) return text.substring(index + 1);
        }
        return text;
    }

    /** The first lines of a text (all of it if it is shorter); null stays null */
    @Nullable
    static String firstLines(@Nullable String text, int maxLines) {
        if (text == null) return null;
        if (maxLines <= 0) return "";
        int index = -1;
        for (int line = 0; line < maxLines; line++) {
            index = text.indexOf('\n', index + 1);
            if (index < 0) return text;
        }
        return text.substring(0, index + 1);
    }

    /** The end of a file (at most maxBytes, starting at a whole line), or null if it cannot be read */
    @Nullable
    static String readTail(File file, int maxBytes) {
        if (!file.isFile()) return null;
        try (RandomAccessFile in = new RandomAccessFile(file, "r")) {
            long length = in.length();
            long start = Math.max(0, length - maxBytes);
            in.seek(start);
            byte[] bytes = new byte[(int) (length - start)];
            in.readFully(bytes);
            String text = new String(bytes, StandardCharsets.UTF_8);
            if (start > 0) {
                int firstNewLine = text.indexOf('\n');
                if (firstNewLine >= 0) text = text.substring(firstNewLine + 1); // the first line is cut in the middle
            }
            return text;
        } catch (IOException | RuntimeException e) {
            return null;
        }
    }

    /** The beginning of a file (at most maxBytes), or null if it cannot be read */
    @Nullable
    static String readHead(File file, int maxBytes) {
        if (!file.isFile()) return null;
        try (RandomAccessFile in = new RandomAccessFile(file, "r")) {
            byte[] bytes = new byte[(int) Math.min(in.length(), maxBytes)];
            in.readFully(bytes);
            return new String(bytes, StandardCharsets.UTF_8);
        } catch (IOException | RuntimeException e) {
            return null;
        }
    }
}
