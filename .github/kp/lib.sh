#!/usr/bin/env bash
# Shared helpers of the K-Projects emulator tests (play.sh and game.sh). Source it after setting
#   OUT  - the output folder          PKG - the package name of the app under test
#   TAG  - the name shown in the log lines
# It talks to the emulator with adb, so it only works inside the emulator step of the workflow.
# A script that uses must_tap has to define finish() itself (the verdict is the script's business).

GAME_HOME="/sdcard/Android/data/$PKG/files"
PROFILES="$GAME_HOME/.minecraft/launcher_profiles.json"
LAUNCHER_LOG="$GAME_HOME/launcher-log.txt"
mkdir -p "$OUT"

log() { echo "[$TAG $(date +%H:%M:%S)] $*"; }
shot() { adb exec-out screencap -p > "$OUT/$1.png" || true; }
pids() { adb shell pidof "$@" 2>/dev/null | tr -d '\r'; }
top_activity() {
  adb shell dumpsys activity activities 2>/dev/null | grep -m1 -E "topResumedActivity|mResumedActivity" \
    | sed -E 's/.* u0 //; s/ t[0-9]+\}.*//'
}
dump_views() { adb shell dumpsys activity top 2>/dev/null | tr -d '\r'; }

# The text of everything on the screen (the system accessibility dump), needed for dialogs.
# It can fail while the screen is busy, so callers just try again later.
ui_dump() {
  adb shell rm -f /sdcard/kp-ui.xml > /dev/null 2>&1
  if ! adb shell uiautomator dump /sdcard/kp-ui.xml > "$OUT/uidump-last.txt" 2>&1; then
    head -c 400 "$OUT/uidump-last.txt" >> "$OUT/uidump-errors.txt"
    return 1
  fi
  # the redirect empties ui.xml first, so a failed dump never leaves an old screen behind
  adb exec-out cat /sdcard/kp-ui.xml > "$OUT/ui.xml" 2>/dev/null
  if [ ! -s "$OUT/ui.xml" ]; then
    head -c 400 "$OUT/uidump-last.txt" >> "$OUT/uidump-errors.txt"
    return 1
  fi
}
ui_has() { grep -q -F "$1" "$OUT/ui.xml" 2>/dev/null; }
# "x y" of the center of the node whose text is $1 (upper or lower case does not matter: the dump has the text of the
# screen, so the button "Microsoft login" of a dialog shows up as "MICROSOFT LOGIN"), from the last ui_dump
ui_center_of() {
  python3 - "$OUT/ui.xml" "$1" <<'PY'
import re, sys
xml = open(sys.argv[1], encoding="utf-8", errors="replace").read()
key = sys.argv[2].casefold()
for m in re.finditer(r"<node [^>]*>", xml):
    node = m.group(0)
    text = re.search(r'\btext="([^"]*)"', node)
    if text and text.group(1).casefold() == key:
        b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', node)
        l, t, r, bt = map(int, b.groups())
        print((l + r) // 2, (t + bt) // 2)
        sys.exit(0)
sys.exit(1)
PY
}
# "x y" of the center of the visible view with the resource id $1 (for example account_spinner), from the last ui_dump.
# These are screen coordinates. (The view dump of "dumpsys activity top" is no help here: its bounds are relative to the
# parent view, and tapping them hit the status bar instead of the account spinner.)
ui_center_of_id() {
  python3 - "$OUT/ui.xml" "$1" <<'PY'
import re, sys
xml = open(sys.argv[1], encoding="utf-8", errors="replace").read()
want = ":id/" + sys.argv[2]
for m in re.finditer(r"<node [^>]*>", xml):
    node = m.group(0)
    rid = re.search(r'resource-id="([^"]*)"', node)
    if not rid or not rid.group(1).endswith(want):
        continue
    b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', node)
    if not b:
        continue
    l, t, r, bt = map(int, b.groups())
    if r <= l or bt <= t:
        continue
    print((l + r) // 2, (t + bt) // 2)
    sys.exit(0)
sys.exit(1)
PY
}
# Tap the view with the resource id $1. The screen is dumped again every time, so the position is the current one.
# A busy emulator makes the system launcher show "isn't responding" again and again (every one of them covers the app
# and swallows the tap), so such a dialog is closed inside the loop and the view is looked for again.
tap_id() {
  local xy x y try
  for try in $(seq 1 10); do
    if ui_dump; then
      if anr_dialog_close; then sleep 1; continue; fi
      if xy="$(ui_center_of_id "$1")" && [ -n "$xy" ]; then
        read -r x y <<< "$xy"
        adb shell input tap "$x" "$y"
        log "tapped $1 at $x,$y"
        return 0
      fi
    fi
    sleep 3
  done
  log "view $1 not found"
  return 1
}
# The soft keyboard covers the lower part of the screen. BACK closes it, but only if it is open: without a keyboard
# BACK would leave the screen.
hide_keyboard() {
  if adb shell dumpsys input_method 2>/dev/null | grep -q 'mInputShown=true'; then
    adb shell input keyevent 4
    sleep 1
    log "closed the soft keyboard"
  fi
}

# "x y|message" of an open dialog of the app under test (its first button and its text), from the last ui_dump
ui_app_dialog() {
  python3 - "$OUT/ui.xml" "$PKG" <<'PY'
import re, sys
xml = open(sys.argv[1], encoding="utf-8", errors="replace").read()
pkg = sys.argv[2]
button = message = None
for m in re.finditer(r"<node [^>]*>", xml):
    node = m.group(0)
    if 'package="%s"' % pkg not in node:
        continue
    rid = re.search(r'resource-id="([^"]*)"', node)
    if not rid:
        continue
    if rid.group(1) == "android:id/button1" and button is None:
        b = re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', node)
        l, t, r, bt = map(int, b.groups())
        button = "%d %d" % ((l + r) // 2, (t + bt) // 2)
    if rid.group(1) == "android:id/message" and message is None:
        text = re.search(r'\btext="([^"]*)"', node)
        message = text.group(1) if text else ""
if button is None:
    sys.exit(1)
print("%s|%s" % (button, (message or "").replace("\n", " ")[:200]))
PY
}

# A busy emulator makes some process (here: the system launcher, "Pixel Launcher isn't responding") show an ANR dialog.
# It is drawn over the app and swallows every tap, so no UI step can work while it is there. (The first version of the
# play test never noticed it: every tap was ignored and the test still ended without an error.) The dialog is closed
# with "Wait"; the ANR lines of the log say afterwards which process it was, the launcher of the system or the app.
anr_dialog_close() {
  ui_has "responding" || return 1
  local x y
  log "an 'isn't responding' dialog is in the way: $(grep -o -E 'text="[^"]*responding[^"]*"' "$OUT/ui.xml" | head -1)"
  if read -r x y <<< "$(ui_center_of 'Wait')" && [ -n "${x:-}" ]; then
    adb shell input tap "$x" "$y"
    log "closed it with 'Wait' at $x,$y"
  else
    adb shell input keyevent 4
    log "no 'Wait' button found, sent BACK"
  fi
}
dismiss_system_dialogs() {
  local round
  for round in 1 2 3 4 5 6; do
    if ! ui_dump; then sleep 2; continue; fi
    anr_dialog_close || return 0
    sleep 3
  done
}

# Evidence for the report: the logs of the app, what is on the device, what crashed, which process hung.
collect() {
  adb shell cat "$LAUNCHER_LOG" > "$OUT/launcher-log.txt" 2>&1
  adb shell cat "$GAME_HOME/latestlog.txt" > "$OUT/latestlog.txt" 2>&1
  adb shell ls -la "$GAME_HOME" "$GAME_HOME/.minecraft" > "$OUT/files.txt" 2>&1
  # a debug build lets us look into the private folder (the runtimes that were unpacked from the APK)
  adb shell run-as "$PKG" ls -la files files/runtimes >> "$OUT/files.txt" 2>&1
  adb shell cat "$PROFILES" > "$OUT/launcher_profiles.json" 2>&1
  adb shell dumpsys window windows 2>/dev/null | tr -d '\r' | grep -E 'Window #|mCurrentFocus|mFocusedApp' > "$OUT/windows.txt" 2>&1
  adb logcat -d -v threadtime > "$OUT/logcat-full.txt" 2>&1
  grep -E 'ANR in |Application Not Responding|am_anr' "$OUT/logcat-full.txt" | head -20 > "$OUT/anr.txt"
  grep -E 'FATAL EXCEPTION|Fatal signal|SIGSEGV|SIGABRT|hs_err|UnsatisfiedLinkError|ShowErrorActivity|Process: net\.kdt' -A6 "$OUT/logcat-full.txt" \
    | head -150 > "$OUT/problems.txt"
  grep -E "pojav|kdt|LWJGL|Minecraft|JREUtils|libjvm|MinecraftDownloader|NewMCDownloader|MicrosoftLogin|KPSTUB|${KP_LOG_EXTRA:-NOTHING-EXTRA}" "$OUT/logcat-full.txt" \
    | grep -v -E 'AppsFilter|SafetyLabel|SdkSandbox|GameManager|avc:' | head -c 250000 > "$OUT/logcat-app.txt"
  rm -f "$OUT/logcat-full.txt"
}

must_tap() {
  dismiss_system_dialogs
  if ! tap_id "$1"; then
    shot "fail-$1"
    cp "$OUT/ui.xml" "$OUT/ui-fail-$1.xml" 2>/dev/null || true
    log "giving up: view $1 missing (top: $(top_activity))"
    finish "ui_step_failed_$1"
  fi
}

# Wait until the emulator has booted and make the screen quiet
kp_boot() {
  adb wait-for-device
  for _ in $(seq 1 90); do
    [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ] && break
    sleep 2
  done
  adb shell input keyevent 82 || true
  adb shell settings put global window_animation_scale 0 || true
  adb shell settings put global transition_animation_scale 0 || true
  adb shell settings put global animator_duration_scale 0 || true
}

kp_install() {
  log "installing $1"
  adb install -r -g "$1" 2>&1 | tee "$OUT/install.txt"
  if ! grep -q Success "$OUT/install.txt"; then
    log "INSTALL FAILED"
    echo "result=install_failed" > "$OUT/summary.txt"
    exit 1
  fi
}

kp_start_app() {
  adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 2>&1 | tail -1
}

# The steps of a user who makes a Local account: account list -> Local account -> name -> log in
kp_local_account_steps() {
  must_tap account_spinner
  sleep 4
  shot 02-auth-method
  must_tap button_local_authentication
  sleep 4
  shot 03-local-login
  must_tap login_edit_email
  sleep 2
  adb shell input text KProjectsTest
  sleep 2
  hide_keyboard
  shot 04-typed
  must_tap login_button
  sleep 6
  shot 05-after-login
  log "top activity: $(top_activity)"
}

# Create a Local account the way a user does. A busy emulator can swallow a tap (every "isn't responding" dialog does),
# and then the test goes on without an account and PLAY only opens the list of accounts (this is what happened once and it
# looked like a problem of the launcher). So the result is checked - the name is on the account card afterwards - and the
# steps are repeated from a fresh start of the launcher, up to three times.
kp_local_account() {
  local attempt
  for attempt in 1 2 3; do
    kp_local_account_steps
    sleep 2
    if ui_dump && grep -q -E 'text="KProjectsTest" resource-id="[^"]*:id/account_item"' "$OUT/ui.xml"; then
      log "the account exists (attempt $attempt)"
      return 0
    fi
    log "the account is not on the account card after attempt $attempt"
    shot "05-account-missing-$attempt"
    cp "$OUT/ui.xml" "$OUT/ui-account-missing-$attempt.xml" 2>/dev/null || true
    adb shell am force-stop "$PKG"
    sleep 2
    kp_start_app
    sleep 25
    dismiss_system_dialogs
  done
  log "giving up: the account could not be created"
  finish "account_not_created"
}

# PLAY does nothing while the launcher still has a task of its own (the unpacking of the Java runtime after the first
# start: "Tasks are in progress, please wait"), and a busy emulator needs minutes for it. The task bar of the launcher
# (progress_layout) is gone when nothing runs, so wait for that.
kp_wait_no_tasks() {
  local limit="${1:-300}" waited=0
  while [ "$waited" -lt "$limit" ]; do
    if ui_dump && ! anr_dialog_close; then
      if ! ui_center_of_id progress_layout > /dev/null 2>&1; then
        log "no task of the launcher is running (waited ${waited}s)"
        return 0
      fi
    fi
    sleep 5
    waited=$((waited + 5))
  done
  log "a task of the launcher still runs after ${limit}s"
  return 1
}

# Press PLAY and make sure that the launcher has accepted the press: a tap can be swallowed by a dialog of the system.
# The launcher writes "Checking the files of <version>" to launcher-log.txt as soon as it has accepted it.
kp_press_play() {
  local version="$1" attempt waited
  kp_wait_no_tasks 300 || true
  for attempt in 1 2 3 4; do
    must_tap play_button
    log "PLAY pressed for $version (attempt $attempt)"
    for waited in 1 2 3 4 5 6 7 8; do
      sleep 3
      if adb shell grep -q "Checking the files of $version" "$LAUNCHER_LOG" 2>/dev/null; then
        log "the launcher accepted PLAY"
        return 0
      fi
    done
    log "the launcher has not accepted PLAY yet"
    kp_wait_no_tasks 120 || true
  done
  log "the launcher never logged the check of $version"
  return 1
}

# Select the version of the default profile. The app has to be stopped, it writes the file itself.
kp_set_profile_version() {
  local tmp
  adb shell am force-stop "$PKG"
  sleep 2
  tmp="$(mktemp)"
  if adb pull "$PROFILES" "$tmp" > /dev/null 2>&1; then
    python3 - "$tmp" "$1" <<'PY'
import json, sys
path, ver = sys.argv[1], sys.argv[2]
data = json.load(open(path))
for prof in data.get("profiles", {}).values():
    if isinstance(prof, dict) and "lastVersionId" in prof:
        prof["lastVersionId"] = ver
json.dump(data, open(path, "w"))
PY
    put_file "$tmp" "$PROFILES"
    log "profile version set to $1"
  else
    log "could not read $PROFILES (continuing with the default version)"
  fi
  rm -f "$tmp"
}

# Make a file in the game folder belong to the app. Last resort for put_file: the emulator image is a userdebug build, so
# "adb root" is allowed and root may change the owner (run-as cannot be used, the app's folder on /sdcard is closed to it).
own_as_app() {
  local file="$1" uid
  uid="$(adb shell pm list packages -U "$PKG" 2>/dev/null | tr -d '\r' | sed -n "s/^package:$PKG uid://p" | head -1)"
  if [ -z "$uid" ]; then log "could not find the uid of $PKG"; return 1; fi
  adb root > "$OUT/adb-root.txt" 2>&1 || true
  adb wait-for-device
  sleep 2
  if ! adb shell chown "$uid:ext_data_rw" "$file" > "$OUT/chown.txt" 2>&1; then
    log "chown failed: $(head -c 200 "$OUT/chown.txt" | tr '\n' ' ')"
  fi
  adb unroot > /dev/null 2>&1 || true
  adb wait-for-device
  sleep 2
}

# Put a local file into the game folder of the app.
#
# "adb push" onto a file that exists already (launcher_profiles.json: the app makes it at its first start) replaces it with
# a file that belongs to the shell user (mode 644). The app cannot write to such a file: a Java 17 / 21 game makes the
# launcher save launcher_profiles.json, and that failed with "open failed: EACCES". This is a result of the test, not of
# the app: on a real device the app makes and changes its own files. So a file that exists is written in place, with the
# redirection of the shell (it keeps its owner, the app); only a new file is pushed (the app only reads those: the stub).
# If an old file still ends up with another owner, own_as_app is the last resort. The owner is written to the log.
put_file() {
  local src="$1" dst="$2" how=pushed owner existed=no
  adb shell mkdir -p "$(dirname "$dst")"
  if adb shell "test -f '$dst'" > /dev/null 2>&1; then
    existed=yes
    if adb shell "cat > '$dst'" < "$src" > "$OUT/put-file.txt" 2>&1; then
      how=written-in-place
    else
      log "could not write $(basename "$dst") in place: $(head -c 200 "$OUT/put-file.txt" | tr '\n' ' ')"
      adb push "$src" "$dst" > /dev/null 2>&1
    fi
  else
    adb push "$src" "$dst" > /dev/null 2>&1
  fi
  owner="$(adb shell stat -c %U "$dst" 2>/dev/null | tr -d '\r')"
  if [ "$existed" = yes ] && [ "$owner" = shell ]; then
    own_as_app "$dst"
    how="$how+chown"
    owner="$(adb shell stat -c %U "$dst" 2>/dev/null | tr -d '\r')"
  fi
  log "$(basename "$dst") $how, owner '$owner', mode $(adb shell stat -c %a "$dst" 2>/dev/null | tr -d '\r')," \
      "$(adb shell stat -c %s "$dst" 2>/dev/null | tr -d '\r') bytes"
}
