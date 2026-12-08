# K-Launcher — notice / bildirim

K-Launcher is a modified version of **[PojavLauncher](https://github.com/PojavLauncherTeam/PojavLauncher)**,
which is based on **[Boardwalk](https://github.com/zhuowei/Boardwalk)**.
The original work is licensed under the **GNU Lesser General Public License v3.0** (see [`LICENSE`](./LICENSE)).
This modified version is distributed under the same license.

This file lists the changes of the **download, account and diagnostics code** and of the **CI** (branch `v3_openjdk`).
The interface of this branch (blue and cyan theme, K-Launcher name and logo), the on-demand Java runtime download and
the null-safety fixes of the launcher screens were made by the K-Launcher project itself and are not described here.

## What was changed

### Build workflow (`.github/workflows/android.yml`)

- Unit tests run before the APK is built (`gradle :app_pojavlauncher:testDebugUnitTest`).
- The failing Windows emulator job was replaced by a Linux job with hardware acceleration (KVM): it installs the debug APK in an
  Android 14 emulator, starts the launcher and fails when `LauncherActivity` is not reached, the process dies, or the log shows a crash,
  an ANR, a `NullPointerException` in launcher code or a missing class / library (`.github/ci/launcher-startup-test.sh`).
  It does not start Minecraft and does not take screenshots.
- Only an APK that passed that job is attached to the pre-release `k-launcher-latest`.

### Download and account repair (functional changes)

Pressing PLAY with a Local account ended with `java.lang.RuntimeException: Download failed. Please make sure you are logged in with a Microsoft Account`.
The cause is a deliberate rule of upstream PojavLauncher (`isLocalProfile` in `MinecraftDownloader`): a Local account never downloads game files.
That rule was **kept** (it is the licence rule; nothing imitates a Microsoft account or its rights). What changed is everything around it:

- `tasks/MinecraftDownloader.java`: a Local account is told *before* any work starts which files are missing
  (`LocalAccountDownloadException`, a dialog with a "Microsoft login" button instead of a stack trace); optional files that do not exist are
  skipped for a Local account instead of blocking it; only one download can run at a time; the same file is never scheduled twice;
  an optional file is skipped only when the server says it does not exist (HTTP 404/410), every other failure stops the download;
  a cancelled download no longer reports "done"; progress values are guarded; the version file errors have their own messages.
- `utils/DownloadUtils.java`, `utils/HttpStatusException.java`: HTTP status handling (404/410 stay `FileNotFoundException`, 401/403/429/5xx have their own
  exceptions), a limited number of retries with back-off and `Retry-After` for timeouts, lost connections, 408/425/429/5xx; files are written to
  `<name>.part` and moved into place only when complete (an interrupted download never leaves a half file that looks finished, and a failed
  re-download keeps the old file); the received length is compared with `Content-Length`; a file whose SHA-1 stays wrong after several downloads
  is deleted and reported; a file that cannot be read for the SHA-1 check no longer counts as verified; the HEAD request no longer disables input
  (the Java class library refuses to read its status otherwise).
- `mirrors/DownloadMirror.java`: any failure of a mirror (not only "not found") falls back to the official server.
- `utils/DownloadErrors.java`, `lifecycle/ContextAwareDoneListener.java`, `values*/strings.xml` (English and Turkish): the dialog shows what happened and what to do
  (no internet, file not found, verification failed, no space, Java runtime missing, unsupported version, rate limit, server error, Local account) plus one
  line of technical details; the stack trace stays behind "Show more".
- `utils/LauncherLog.java`: technical details of failed downloads and logins go to `launcher-log.txt` in the game folder (rotated at 512 KB, never contains tokens);
  the first line of every start says which device it is (model, Android, ABI, memory page size, RAM), because a crash on one phone and not on another is only
  explainable with that (new phones can use 16 KB memory pages, the native libraries of this build are made for 4 KB).
- `utils/BugReport.java`, `Tools.shareLog`: "Share logs" (main menu and the dialog that appears when the game ends with an error) sends one report file
  (`K-Launcher-report.txt`: device, settings, `launcher-log.txt`, the end of `latestlog.txt`, `latestcrash.txt`, the newest `hs_err_pid*.log`) instead of
  `latestlog.txt` alone; access tokens, bearer tokens, web tokens and passwords are replaced by `[hidden]` before the file is written.
- `authenticator/microsoft/MicrosoftBackgroundLogin.java`: connect/read time-outs (a dead network no longer blocks the login forever), no tokens or codes in
  the logs, a Minecraft profile that cannot be read because of a temporary error or an expired token is **not** treated as "does not own the game" any more
  (only HTTP 404 means that), the token lifetime is taken from the server, clear messages for no internet / session no longer valid / server error / rate limit.
- `com/kdt/mcgui/mcAccountSpinner.java`, `LauncherActivity.java`, `value/MinecraftAccount.java`: the selected account keeps the renewed session, PLAY renews an expired
  Microsoft session first (and does not wait for a renewal that already failed, so an installed game can still be played offline), and a second PLAY press
  cannot start a second download.
- Tests: JUnit tests under `app_pojavlauncher/src/test` (a local HTTP server checks the status handling, retries, truncated bodies and SHA-1 logic) run in
  the Android CI workflow before the APK is built.

The code that starts the game (renderers, controls, input) was not changed by this work.
The Java package name (`net.kdt.pojavlaunch`) is unchanged. The debug APK has the `applicationId` `net.kdt.pojavlaunch.debug` (upstream's debug suffix), so it
installs next to an official PojavLauncher and does not share its data.

## Upstream status

PojavLauncher's own README says the project is discontinued (last commit: "Discontinued", 2025-09-23).
This build does not receive upstream fixes.

## Your obligations when you distribute a build

- Keep `LICENSE` and this notice, and keep the credit to PojavLauncher and Boardwalk.
- Publish the complete source of the version you distribute under LGPLv3 (this repository is that source).
- Do not present the app as an official Minecraft, Mojang, Microsoft or PojavLauncher product.
  *Minecraft is a trademark of Mojang AB / Microsoft; K-Launcher is not affiliated with them.*

This is a summary, not legal advice. Read the license text yourself.

## Türkçe özet

K-Launcher, LGPLv3 lisanslı PojavLauncher'ın (Boardwalk tabanlı) değiştirilmiş hâlidir. Arayüz ve marka K-Launcher projesine aittir; bu dosya yalnızca
indirme/hesap/günlük kodundaki düzeltmeleri ve CI ayarlarını anlatır.
Local hesapla Oyna'ya basınca çıkan "Download failed" hatasının nedeni, upstream'in bilerek koyduğu bir kural vardır (Local hesap oyun dosyası indiremez).
Bu kural korundu; artık anlaşılır bir pencere çıkıyor ve Microsoft ile giriş yapmayı öneriyor. İndirme motoru (HTTP durum kodları, yeniden deneme, `.part` ile güvenli yazma,
SHA-1 doğrulama), Microsoft oturum yenileme, `launcher-log.txt` günlüğü ve "Share logs" ile tek dosyalık hata raporu eklendi; testler CI'da çalışıyor.
CI'da Windows emülatör işi yerine Linux emülatör testi var: APK kurulur, K-Launcher açılır, çökme olursa iş kırmızı olur. APK'yı yalnızca bu test geçerse yayınlanır.
Paket adı ve `applicationId` aynı kaldı. PojavLauncher artık geliştirilmiyor; bu sürüm upstream düzeltmelerini almaz.
Bir sürümü dağıtırsan `LICENSE` dosyasını ve bu bildirimi koru, PojavLauncher/Boardwalk atfını silme ve dağıttığın sürümün kaynak kodunu LGPLv3 altında açık tut.
Bu bir hukuki tavsiye değildir.
