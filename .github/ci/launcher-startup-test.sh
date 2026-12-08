#!/usr/bin/env bash
# K-Launcher startup test for the Android CI (job "emulator-startup-test" of android.yml).
# It runs inside the emulator step, where adb is available. It installs the debug APK, starts the launcher and
# checks that it really comes up and stays up. It does NOT start Minecraft and takes NO screenshots.
# The script exits with an error as soon as one check failed, so a broken launcher turns the CI red.
#
# Checks:
#   1. the APK installs, the application id is net.kdt.pojavlaunch.debug, the launcher entry of the manifest resolves
#   2. a cold start reaches LauncherActivity (resumed) within the time limit
#   3. LauncherActivity stays resumed and its process stays alive; the main screen has the play button and the version list
#   4. no account / default profile: pressing PLAY does not crash (the add-account screen has to open instead)
#   5. a launcher_profiles.json without any profile does not crash the launcher
#   6. a second start of the already initialised launcher reaches LauncherActivity again
#   7. the log of the whole run has no crash of the launcher: no FATAL EXCEPTION, no signal, no ANR, no
#      NullPointerException in launcher code, no failed class loading / layout inflation / native library
#   8. the data folders exist (game folder, profiles, launcher-log.txt); the Java runtimes are only reported
# Usage: launcher-startup-test.sh <apk> <output-dir>
set -u
APK="$1"
OUT="$2"
PKG=net.kdt.pojavlaunch.debug
MAIN_ACTIVITY=net.kdt.pojavlaunch.LauncherActivity
TAG=startup
START_LIMIT="${START_LIMIT:-240}"   # seconds until LauncherActivity has to be resumed after the first start
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/adb-helpers.sh"              # adb helpers (ui_dump, anr_dialog_close ...), they also create $OUT

FAILED=0
RESULTS="$OUT/summary.txt"
: > "$RESULTS"
check() { # check <ok|fail> <text>
  if [ "$1" = ok ]; then echo "OK    $2" | tee -a "$RESULTS"
  else echo "FAIL  $2" | tee -a "$RESULTS"; FAILED=$((FAILED + 1)); fi
}
info() { echo "INFO  $*" | tee -a "$RESULTS"; }

resumed_line() { adb shell dumpsys activity activities 2>/dev/null | tr -d '\r' | grep -m1 -E 'topResumedActivity|mResumedActivity'; }
launcher_resumed() { resumed_line | grep -q -E "$PKG/(net\.kdt\.pojavlaunch)?\.?LauncherActivity"; }
app_pid() { pids "$PKG:launcher"; }

# Wait until LauncherActivity is resumed; system dialogs ("... isn't responding") that cover it are closed.
wait_for_launcher() { # wait_for_launcher <seconds>
  local deadline=$(( $(date +%s) + $1 )) round=0
  while [ "$(date +%s)" -lt "$deadline" ]; do
    if launcher_resumed; then return 0; fi
    round=$((round + 1))
    if [ $((round % 3)) -eq 0 ] && ui_dump; then anr_dialog_close || true; fi
    sleep 3
  done
  return 1
}

save_state() { # save_state <name>: what the screen and the activity stack looked like (for the logs)
  adb shell dumpsys activity activities > "$OUT/activities-$1.txt" 2>&1
  adb shell dumpsys window windows 2>/dev/null | tr -d '\r' | grep -E 'Window #|mCurrentFocus|mFocusedApp' > "$OUT/windows-$1.txt" 2>&1
  ui_dump && cp "$OUT/ui.xml" "$OUT/ui-$1.xml" || true
}

boot_ready
adb shell getprop ro.build.version.release | tr -d '\r' | sed 's/^/Android /' > "$OUT/device.txt"
adb shell getprop ro.product.cpu.abi | tr -d '\r' >> "$OUT/device.txt"
info "emulator: $(tr '\n' ' ' < "$OUT/device.txt")"

# ---- 1. install, application id, manifest entry -------------------------------------------------------------
adb install -r -g "$APK" 2>&1 | tee "$OUT/install.txt"
if grep -q Success "$OUT/install.txt"; then check ok "the APK installs"; else check fail "the APK did not install: $(head -c 300 "$OUT/install.txt")"; exit 1; fi

if adb shell pm list packages "$PKG" | tr -d '\r' | grep -q -x "package:$PKG"; then check ok "application id is $PKG"
else check fail "package $PKG is not installed (wrong application id?)"; fi
adb shell dumpsys package "$PKG" | tr -d '\r' | grep -E 'versionName|versionCode|targetSdk|minSdk' | head -4 | sed 's/^ */INFO  /' | tee -a "$RESULTS"

entry="$(adb shell cmd package resolve-activity --brief -c android.intent.category.LAUNCHER "$PKG" | tr -d '\r' | tail -1)"
if [ -n "$entry" ] && echo "$entry" | grep -q "^$PKG/"; then check ok "the manifest has a launcher entry: $entry"
else check fail "the manifest has no usable launcher entry (got: '$entry')"; fi

# ---- 2. cold start -------------------------------------------------------------------------------------------
adb logcat -c
adb logcat -b crash -c 2>/dev/null || true
adb shell am force-stop "$PKG"
log "starting the launcher (cold start)"
start_out="$(start_app)"
info "monkey: $start_out"
t0=$(date +%s)
if wait_for_launcher "$START_LIMIT"; then
  check ok "LauncherActivity is resumed ($(( $(date +%s) - t0 )) s after the start)"
else
  save_state cold-start-failed
  check fail "LauncherActivity did not become the resumed activity within ${START_LIMIT} s (top: $(resumed_line))"
fi

# ---- 3. it stays up, the main screen is there ----------------------------------------------------------------
if launcher_resumed; then
  pid_before="$(app_pid)"
  sleep 20
  ui_dump && anr_dialog_close || true
  pid_after="$(app_pid)"
  if launcher_resumed && [ -n "$pid_after" ] && [ "$pid_before" = "$pid_after" ]; then
    check ok "LauncherActivity stayed resumed for 20 s, the process $pid_after stayed alive"
  else
    save_state stays-up-failed
    check fail "the launcher did not stay up (pid $pid_before -> '${pid_after}', top: $(resumed_line))"
  fi
  if ui_dump; then
    cp "$OUT/ui.xml" "$OUT/ui-main.xml"
    for id in play_button mc_version_spinner account_spinner; do
      if grep -q ":id/$id" "$OUT/ui.xml"; then check ok "the main screen shows $id"
      else check fail "the main screen does not show $id"; fi
    done
  else
    check fail "the screen could not be dumped, so the main screen could not be checked"
  fi
fi

# ---- 8 (part). data folders ---------------------------------------------------------------------------------
for f in "$GAME_HOME" "$GAME_HOME/.minecraft/launcher_profiles.json" "$LAUNCHER_LOG"; do
  if adb shell "test -e '$f'"; then check ok "exists: ${f#/sdcard/Android/data/$PKG/}"
  else check fail "missing after the start: $f"; fi
done
adb shell run-as "$PKG" ls -la files files/runtimes > "$OUT/runtime-folders.txt" 2>&1
adb shell ls -la "$GAME_HOME" "$GAME_HOME/.minecraft" >> "$OUT/runtime-folders.txt" 2>&1
if adb shell run-as "$PKG" "ls files/runtimes" 2>/dev/null | tr -d '\r' | grep -q .; then
  info "Java runtimes in the app folder: $(adb shell run-as "$PKG" ls files/runtimes | tr -d '\r' | tr '\n' ' ')"
else
  info "no Java runtime is unpacked yet (they are downloaded on demand, or unpacked when a game starts); not tested here"
fi

# ---- 4. PLAY without an account ------------------------------------------------------------------------------
if launcher_resumed && ui_dump && read -r x y <<< "$(ui_center_of_id play_button)" && [ -n "${x:-}" ]; then
  adb logcat -c
  adb shell input tap "$x" "$y"
  log "tapped PLAY at $x,$y (no account is selected)"
  sleep 8
  ui_dump && anr_dialog_close || true
  if [ -n "$(app_pid)" ]; then check ok "PLAY without an account did not crash the launcher (top: $(resumed_line | sed -E 's/.* u0 //; s/ t[0-9]+\}.*//'))"
  else save_state play-no-account-failed; check fail "the launcher process died after PLAY without an account"; fi
  adb shell input keyevent 4   # BACK: leave the add-account screen
  sleep 3
else
  info "PLAY without an account was not tested (the play button could not be located)"
  check fail "the play button could not be located on the main screen"
fi

# ---- 5. a profiles file without a profile --------------------------------------------------------------------
adb shell am force-stop "$PKG"
sleep 2
printf '{"profiles":{}}' > "$OUT/empty-profiles.json"
if write_in_place "$OUT/empty-profiles.json" "$PROFILES"; then wrote_profiles=yes; else wrote_profiles=no; info "launcher_profiles.json could not be replaced: the empty-profile case was not tested"; fi
adb logcat -c
start_app > /dev/null
if wait_for_launcher 120; then
  sleep 10
  ui_dump && anr_dialog_close || true
  if launcher_resumed && [ -n "$(app_pid)" ]; then
    [ "$wrote_profiles" = yes ] && check ok "a launcher_profiles.json without any profile: the launcher starts and stays up" \
                                || info "the launcher restarted fine (with its own profiles file)"
  else save_state no-profile-failed; check fail "the launcher did not stay up with an empty profile list"; fi
else
  save_state no-profile-failed
  check fail "the launcher did not reach LauncherActivity with an empty profile list (top: $(resumed_line))"
fi

# ---- 6. second start -----------------------------------------------------------------------------------------
adb shell am force-stop "$PKG"
sleep 2
start_app > /dev/null
if wait_for_launcher 120; then check ok "a second start reaches LauncherActivity again"
else save_state second-start-failed; check fail "the second start did not reach LauncherActivity (top: $(resumed_line))"; fi
sleep 5

# ---- 7. the log of the run -----------------------------------------------------------------------------------
adb logcat -d -v threadtime > "$OUT/logcat.txt" 2>&1
adb logcat -b crash -d -v threadtime > "$OUT/logcat-crash.txt" 2>&1 || true
adb shell cat "$LAUNCHER_LOG" > "$OUT/launcher-log.txt" 2>&1
adb shell cat "$PROFILES" > "$OUT/launcher_profiles.json" 2>&1
grep -E 'ANR in |Application Not Responding|am_anr' "$OUT/logcat.txt" | head -20 > "$OUT/anr.txt"
python3 - "$OUT/logcat.txt" "$OUT/logcat-crash.txt" "$PKG" > "$OUT/log-findings.txt" <<'PY'
import re, sys
pkg = sys.argv[3]
lines = []
for path in sys.argv[1:3]:
    try:
        lines += open(path, encoding="utf-8", errors="replace").read().splitlines()
    except OSError:
        pass
own = re.compile(r"\bat (net\.kdt\.|com\.kdt\.)")
found = []
for i, line in enumerate(lines):
    near = "\n".join(lines[i:i + 12])
    if "FATAL EXCEPTION" in line and ("Process: " + pkg) in near:
        found.append(("FATAL EXCEPTION", i))
    elif "Fatal signal" in line and re.search(r"net\.kdt\.pojavlaunch", line):
        found.append(("native crash (fatal signal)", i))
    elif re.search(r"ANR in " + re.escape(pkg), line):
        found.append(("ANR", i))
    elif "NullPointerException" in line and own.search(near):
        found.append(("NullPointerException in launcher code", i))
    elif re.search(r"UnsatisfiedLinkError", line) and re.search(r"net\.kdt|pojav|lwjgl|libpojav", near, re.I):
        found.append(("UnsatisfiedLinkError", i))
    elif "InflateException" in line and own.search(near):
        found.append(("layout inflation failed", i))
    elif re.search(r"Unable to instantiate (activity|application)", line) and pkg in line:
        found.append(("Unable to instantiate activity/application", i))
    elif re.search(r"(ClassNotFoundException|NoClassDefFoundError|Resources\$NotFoundException)", line) and re.search(r"net\.kdt|com\.kdt", near):
        found.append(("missing class or resource", i))
    elif re.search(r"Unable to find explicit activity class", line) and pkg in line:
        found.append(("activity is not registered in the manifest", i))
for kind, i in found:
    print("== %s (log line %d)" % (kind, i + 1))
    print("\n".join(lines[max(0, i - 1):i + 10]))
print("FINDINGS=%d" % len(found))
PY
findings="$(grep -c '^== ' "$OUT/log-findings.txt")"
if [ "$findings" = 0 ]; then
  check ok "the log of the whole run has no crash, no ANR, no NullPointerException in launcher code, no missing class/library"
else
  check fail "the log has $findings problem(s) of the launcher:"
  grep '^== ' "$OUT/log-findings.txt" | sed 's/^/        /' | tee -a "$RESULTS"
  head -n 80 "$OUT/log-findings.txt"
fi
if [ -s "$OUT/anr.txt" ]; then info "ANR lines in the log (maybe other processes of the emulator):"; head -n 5 "$OUT/anr.txt" | sed 's/^/        /'; fi

echo "----- launcher-log.txt (first lines)"; head -n 20 "$OUT/launcher-log.txt"
echo "----- summary"
cat "$RESULTS"
if [ "$FAILED" -ne 0 ]; then echo "RESULT: FAILED ($FAILED check(s) failed)" | tee -a "$RESULTS"; exit 1; fi
echo "RESULT: PASSED" | tee -a "$RESULTS"
