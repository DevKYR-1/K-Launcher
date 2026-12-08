package net.kdt.pojavlaunch.utils;

import android.app.ActivityManager;
import android.content.Context;
import android.os.Build;
import android.system.Os;
import android.system.OsConstants;
import android.util.Log;

import androidx.annotation.Nullable;

import net.kdt.pojavlaunch.BuildConfig;
import net.kdt.pojavlaunch.Tools;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.OutputStreamWriter;
import java.io.PrintWriter;
import java.io.StringWriter;
import java.io.Writer;
import java.nio.charset.StandardCharsets;
import java.text.SimpleDateFormat;
import java.util.Arrays;
import java.util.Date;
import java.util.Locale;

/**
 * Keeps the technical details of launcher side problems (failed downloads, failed logins) in a text file,
 * so that the user sees a short understandable message while the stack trace is still available
 * for a bug report. The file is "launcher-log.txt" in the game folder, next to the game's "latestlog.txt".
 * It never grows over about 1 MB: when it is too big, it is moved to "launcher-log.old.txt".
 */
public final class LauncherLog {
    private static final String TAG = "LauncherLog";
    private static final String FILE_NAME = "launcher-log.txt";
    private static final String OLD_FILE_NAME = "launcher-log.old.txt";
    private static final long MAX_SIZE = 512 * 1024;
    private static final Object sLock = new Object();
    private static boolean sDeviceLogged;

    private LauncherLog() {}

    /** The file that the log is written to */
    public static File getLogFile() {
        return new File(Tools.DIR_GAME_HOME, FILE_NAME);
    }

    /**
     * Write a problem to logcat and to the launcher log file. Never throws.
     * Never pass secrets (tokens, passwords) here.
     * @param tag the area that has the problem, like "Download"
     * @param message what happened
     * @param throwable the cause with its stack trace, if there is one
     */
    public static void error(String tag, String message, @Nullable Throwable throwable) {
        Log.e(tag, message, throwable);
        write(getLogFile(), tag, message, throwable);
    }

    /** Write a note to logcat and to the launcher log file. Never throws. */
    public static void info(String tag, String message) {
        Log.i(tag, message);
        write(getLogFile(), tag, message, null);
    }

    /**
     * Writes what a bug report needs first - which device this is - once for every start of the app.
     * It is also the only place where it can be seen that a phone uses 16 KB memory pages.
     */
    public static void logDevice(Context context) {
        synchronized (sLock) {
            if(sDeviceLogged) return;
            sDeviceLogged = true;
        }
        info("Device", describeDevice(context));
        String warning = pageSizeWarning(memoryPageSize());
        if(warning != null) info("Device", warning);
    }

    /** The size of a memory page of this device in bytes (4096 for most phones, 16384 for some new ones), or -1 */
    public static long memoryPageSize() {
        try {
            return Os.sysconf(OsConstants._SC_PAGESIZE);
        } catch (Throwable ignored) {
            return -1;
        }
    }

    /** One line about this device: model, Android, ABI, memory page, RAM and the version of the launcher */
    public static String describeDevice(Context context) {
        long ramMegabytes = -1;
        try {
            ActivityManager.MemoryInfo memoryInfo = new ActivityManager.MemoryInfo();
            ((ActivityManager) context.getSystemService(Context.ACTIVITY_SERVICE)).getMemoryInfo(memoryInfo);
            ramMegabytes = memoryInfo.totalMem / (1024 * 1024);
        } catch (Throwable ignored) {}
        return deviceSummary(Build.MANUFACTURER, Build.MODEL, Build.VERSION.RELEASE, Build.VERSION.SDK_INT,
                Arrays.toString(Build.SUPPORTED_ABIS), memoryPageSize(), ramMegabytes, BuildConfig.VERSION_NAME);
    }

    static String deviceSummary(String manufacturer, String model, String androidRelease, int apiLevel,
                                String abis, long pageSize, long ramMegabytes, String launcherVersion) {
        return manufacturer + " " + model + ", Android " + androidRelease + " (API " + apiLevel + "), ABI " + abis
                + ", memory page " + pageSize + " bytes, RAM " + ramMegabytes + " MB, launcher " + launcherVersion;
    }

    /** Null for the usual 4 KB memory pages, a warning for bigger ones (new phones can use 16 KB) */
    static String pageSizeWarning(long pageSize) {
        if(pageSize <= 4096) return null;
        return "This device uses " + (pageSize / 1024) + " KB memory pages. The native libraries of this build and the"
                + " Java 17 / 21 runtimes are made for 4 KB pages, so starting the game can fail with a"
                + " 'dlopen failed ... alignment' message. Please send this line when you report a crash.";
    }

    static void write(File file, String tag, String message, @Nullable Throwable throwable) {
        synchronized (sLock) {
            try {
                File parent = file.getParentFile();
                if(parent != null && !parent.isDirectory() && !parent.mkdirs()) return;
                if(file.length() > MAX_SIZE) {
                    File oldFile = new File(parent, OLD_FILE_NAME);
                    if(oldFile.exists() && !oldFile.delete()) return;
                    if(!file.renameTo(oldFile)) return;
                }
                try (Writer writer = new OutputStreamWriter(new FileOutputStream(file, true), StandardCharsets.UTF_8)) {
                    String time = new SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.ROOT).format(new Date());
                    writer.write(time + " [" + tag + "] " + message + "\n");
                    if(throwable != null) {
                        StringWriter stackTrace = new StringWriter();
                        try (PrintWriter printWriter = new PrintWriter(stackTrace)) {
                            throwable.printStackTrace(printWriter);
                        }
                        writer.write(stackTrace.toString());
                    }
                }
            } catch (IOException | RuntimeException e) {
                // Logging must never break the thing that is being logged
                Log.w(TAG, "Unable to write the launcher log", e);
            }
        }
    }
}
