package net.kdt.pojavlaunch.utils;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Rule;
import org.junit.Test;
import org.junit.rules.TemporaryFolder;

import java.io.File;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.Locale;

public class BugReportTest {
    @Rule
    public TemporaryFolder mTemp = new TemporaryFolder();

    private File write(String name, String text) throws IOException {
        File file = new File(mTemp.getRoot(), name);
        Files.write(file.toPath(), text.getBytes(StandardCharsets.UTF_8));
        return file;
    }

    @Test
    public void maskSecrets_hidesTheAccessTokenInTheListOfLaunchArguments() {
        String masked = BugReport.maskSecrets("Minecraft Args: [--username, Steve, --accessToken, abc123XYZ, --uuid, 0000]");
        assertFalse(masked.contains("abc123XYZ"));
        assertTrue("the rest of the line stays", masked.contains("--username, Steve, --accessToken, [hidden], --uuid, 0000]"));
    }

    @Test
    public void maskSecrets_hidesTheAccessTokenAfterASpaceOrAnEqualsSign() {
        assertEquals("java --accessToken [hidden] --demo", BugReport.maskSecrets("java --accessToken tok-en.123 --demo"));
        assertEquals("--accessToken=[hidden]", BugReport.maskSecrets("--accessToken=tok.en"));
    }

    @Test
    public void maskSecrets_hidesJsonFieldsBearerTokensAndWebTokens() {
        String json = BugReport.maskSecrets("{\"access_token\":\"secretvalue123\",\"refresh_token\": \"M.R3_BAY.-secret\",\"expires_in\":3600}");
        assertFalse(json.contains("secretvalue123"));
        assertFalse(json.contains("M.R3_BAY"));
        assertTrue(json.contains("\"expires_in\":3600"));

        assertEquals("Authorization: Bearer [hidden]", BugReport.maskSecrets("Authorization: Bearer abcdefghijklmnop123"));
        assertEquals("a [hidden] b", BugReport.maskSecrets("a eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.abcDEF123_-xyz b"));
        assertEquals("password=[hidden]", BugReport.maskSecrets("password=hunter2"));
    }

    @Test
    public void maskSecrets_gives_the_same_result_when_it_runs_twice() {
        String[] samples = {
                "--accessToken=tok.en",
                "[--accessToken, abc123XYZ, --uuid, 0000]",
                "{\"access_token\":\"secretvalue123\",\"expires_in\":3600}",
                "Authorization: Bearer abcdefghijklmnop123",
                "password=hunter2 refreshToken: abc",
        };
        for (String sample : samples) {
            String once = BugReport.maskSecrets(sample);
            assertEquals(once, BugReport.maskSecrets(once));
            assertFalse(once, once.contains("]]"));
        }
    }

    @Test
    public void maskSecrets_leavesOrdinaryLinesAlone() {
        String line = "2026-11-29 12:00:00 [Download] Preparing 1.20.1 failed: Unable to download https://example.com/a.jar";
        assertEquals(line, BugReport.maskSecrets(line));
    }

    @Test
    public void lastLines_keepsTheEnd() {
        assertEquals("b\nc\n", BugReport.lastLines("a\nb\nc\n", 2));
        assertEquals("b\nc", BugReport.lastLines("a\nb\nc", 2));
        assertEquals("a\nb\nc\n", BugReport.lastLines("a\nb\nc\n", 3));
        assertEquals("a\nb\nc\n", BugReport.lastLines("a\nb\nc\n", 10));
        assertEquals("", BugReport.lastLines("a\nb\n", 0));
        assertEquals("", BugReport.lastLines("", 5));
        assertNull(BugReport.lastLines(null, 5));
    }

    @Test
    public void firstLines_keepsTheBeginning() {
        assertEquals("a\nb\n", BugReport.firstLines("a\nb\nc\n", 2));
        assertEquals("a\nb\nc\n", BugReport.firstLines("a\nb\nc\n", 3));
        assertEquals("a\nb\nc", BugReport.firstLines("a\nb\nc", 5));
        assertEquals("", BugReport.firstLines("a\nb\n", 0));
        assertNull(BugReport.firstLines(null, 5));
    }

    @Test
    public void readTail_startsAtAWholeLine_andIsNullForAMissingFile() throws Exception {
        StringBuilder text = new StringBuilder();
        for (int i = 0; i < 1000; i++) text.append(String.format(Locale.ROOT, "line-%04d\n", i));
        File file = write("latestlog.txt", text.toString());

        String tail = BugReport.readTail(file, 105);
        assertTrue(tail.endsWith("line-0999\n"));
        assertTrue("a line that is cut in the middle is dropped", tail.startsWith("line-"));
        assertTrue(tail.length() <= 105);
        assertEquals("a small file is read whole", text.toString(), BugReport.readTail(file, 1_000_000));
        assertNull(BugReport.readTail(new File(mTemp.getRoot(), "missing.txt"), 100));
    }

    @Test
    public void readHead_readsTheBeginning() throws Exception {
        File file = write("hs_err_pid1.log", "# A fatal error has been detected\n# SIGSEGV\n");
        assertEquals("# A fatal error has been detected\n# SIGSEGV\n", BugReport.readHead(file, 1000));
        assertEquals("# A fatal", BugReport.readHead(file, 9));
        assertNull(BugReport.readHead(new File(mTemp.getRoot(), "missing.log"), 10));
    }

    @Test
    public void section_saysWhenAFileIsMissingOrEmpty_andHidesSecrets() {
        StringBuilder out = new StringBuilder();
        BugReport.section(out, "A", null);
        BugReport.section(out, "B", "  \n");
        BugReport.section(out, "C", "text with --accessToken abc.def.ghi123456");
        String text = out.toString();
        assertTrue(text.contains("===== A =====\n(file not found)\n"));
        assertTrue(text.contains("===== B =====\n(empty)\n"));
        assertTrue(text.contains("===== C =====\ntext with --accessToken [hidden]\n"));
    }
}
