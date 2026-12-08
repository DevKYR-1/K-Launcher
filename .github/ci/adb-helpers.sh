#!/usr/bin/env bash
# adb helpers of the emulator startup test (launcher-startup-test.sh sources this file).
# Set PKG (package name), OUT (output folder) and TAG (name in the log lines) first. They only work in the emulator step.

GAME_HOME="/sdcard/Android/data/$PKG/files"
PROFILES="$GAME_HOME/.minecraft/launcher_profiles.json"
LAUNCHER_LOG="$GAME_HOME/launcher-log.txt"
mkdir -p "$OUT"

log() { echo "[$TAG $(date +%H:%M:%S)] $*"; }
pids() { adb shell pidof "$@" 2>/dev/null | tr -d '\r'; }

# The text and views of the screen (the system accessibility dump). It can fail while the screen is busy: callers try again later.
ui_dump() {
  adb shell rm -f /sdcard/ci-ui.xml > /dev/null 2>&1
  adb shell uiautomator dump /sdcard/ci-ui.xml > "$OUT/uidump-last.txt" 2>&1 || return 1
  # the redirect empties ui.xml first, so a failed dump never leaves an old screen behind
  adb exec-out cat /sdcard/ci-ui.xml > "$OUT/ui.xml" 2>/dev/null
  [ -s "$OUT/ui.xml" ]
}
ui_has() { grep -q -F "$1" "$OUT/ui.xml" 2>/dev/null; }

# "x y" (screen coordinates) of the center of the node whose text is $1, from the last ui_dump. Case does not matter.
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

# "x y" (screen coordinates) of the center of the visible view with the resource id $1 (for example play_button), from the last ui_dump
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

# A busy CI emulator makes some process (often the system launcher: "Pixel Launcher isn't responding") show an ANR dialog.
# It is drawn over the app and swallows every tap. It is closed with "Wait". Whether it was a process of the launcher under
# test is decided by the ANR lines of the log (see launcher-startup-test.sh), not by this dialog.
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

# Wait until the emulator has booted and make the screen quiet
boot_ready() {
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

# Start the app the way the home screen does (the launcher entry of the manifest)
start_app() { adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 2>&1 | tail -1; }

# Write a local file over an existing file of the game folder, in place with the shell redirection: the file keeps its owner (the
# app). "adb push" would replace it with a file of the shell user that the app cannot write. Returns 1 if that did not work.
write_in_place() {
  local src="$1" dst="$2"
  adb shell "test -f '$dst'" > /dev/null 2>&1 || return 1
  adb shell "cat > '$dst'" < "$src" > "$OUT/write-in-place.txt" 2>&1 || return 1
  log "$(basename "$dst") written in place, owner '$(adb shell stat -c %U "$dst" 2>/dev/null | tr -d '\r')'"
}
