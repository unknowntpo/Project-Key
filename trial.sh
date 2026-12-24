#!/bin/bash
# Feasibility trial, not a benchmark: installs one Zhuyin input method on a throwaway CI Mac, selects it, types the ten
# made-up rows of rows.tsv twice with learning off, and records what the text view holds.
#   trial.sh taipo|mcbopomofo|apple
# The settings that turn learning off come from KoukeNeko/Project-Key tools/fair-eval/mac/iso.sh @ fedaa5ce (MIT).
set -uo pipefail
[ "${GITHUB_ACTIONS:-}" = true ] || { echo "CI only: this installs an input method and types" >&2; exit 2; }
cd "$(dirname "$0")"
ROOT=$PWD OUT=$PWD/out TIS=$PWD/build/tisctl IMS="$HOME/Library/Input Methods" AS="$HOME/Library/Application Support"
mkdir -p "$OUT/shots" "$IMS" dl
NAME=$1
say() { echo "[$(date +%T)] $*" | tee -a "$OUT/steps.txt"; }
limit() { perl -e 'alarm shift; exec @ARGV or die' "$@"; }
shot() { limit 20 screencapture -x "$OUT/shots/$1.png" || say "screenshot $1 failed"; }
windows() { say "windows at: $1"; limit 60 osascript tools/windows.applescript 2>&1 | tee -a "$OUT/steps.txt"; }
fetch() {  # url sha256 file
  curl -fsSL --retry 3 -o "dl/$3" "$1" && echo "$2  dl/$3" | shasum -a 256 -c - | tee -a "$OUT/steps.txt"
}

case $NAME in
  taipo) PARENT=com.unknowntpo.inputmethod.Taipo SRC=$PARENT.zhuyin SWITCH=left-shift APP="$IMS/Taipo.app" DATA="$AS/Taipo" ;;
  mcbopomofo) PARENT=org.openvanilla.inputmethod.McBopomofo SRC=$PARENT.McBopomofo.Bopomofo SWITCH=source APP="$IMS/McBopomofo.app" DATA="$AS/McBopomofo" ;;
  apple) PARENT=com.apple.inputmethod.TCIM SRC=$PARENT.Zhuyin SWITCH=source APP="/System/Library/Input Methods/TCIM.app" DATA="" ;;
  *) echo "unknown input method $NAME" >&2; exit 2 ;;
esac

machine() {
  sw_vers; sysctl -n machdep.cpu.brand_string hw.model; echo "cores $(sysctl -n hw.ncpu), memory $(($(sysctl -n hw.memsize) / 1048576)) MB"
  echo "virtual machine: $(sysctl -n kern.hv_vmm_present)"; uptime
  echo "session: $(launchctl managername), console user $(stat -f %Su /dev/console)"
  build/mldevices
}
machine 2>&1 | tee "$OUT/machine.txt"
"$TIS" list > "$OUT/sources-before.txt"
shot 00-before; windows "before anything is installed"

say "== install $NAME"
case $NAME in
  taipo)
    fetch https://github.com/unknowntpo/taipo/releases/download/v0.1.4/Taipo-0.1.4-arm64.dmg \
      5fe37cbd9d63c176b4cc98bc820a3d5bcd591011748233ff65fb4f64eb1c6f47 taipo.dmg || exit 1
    hdiutil attach -nobrowse -readonly -mountpoint "$PWD/dl/mnt" dl/taipo.dmg > /dev/null || exit 1
    # what the Install button of the Taipo app does: copy the input method it carries
    ditto dl/mnt/Taipo.app/Contents/Resources/TaipoIME.app "$APP" || exit 1
    hdiutil detach dl/mnt > /dev/null ;;
  mcbopomofo)
    fetch https://github.com/openvanilla/McBopomofo/releases/download/3.1.1/McBopomofo-Installer-3.1.1.zip \
      7e6ae8b717d2c36cbd11a4ad0d23cb8dbaeb6b9e6c48b2de1c4f83655203827a mcb.zip || exit 1
    # what the installer app does: unpack the notarized archive it carries
    ditto -xk dl/mcb.zip dl/mcb && ditto -xk dl/mcb/McBopomofoInstaller.app/Contents/Resources/NotarizedArchives/*.zip dl/mcb2 || exit 1
    ditto "$(find dl/mcb2 -maxdepth 2 -name McBopomofo.app | head -1)" "$APP" || exit 1 ;;
esac
say "version $(defaults read "$APP/Contents/Info.plist" CFBundleShortVersionString) ($(defaults read "$APP/Contents/Info.plist" CFBundleVersion))"
codesign --verify --strict "$APP" 2>&1 | tee -a "$OUT/steps.txt"; say "codesign exit ${PIPESTATUS[0]}"
spctl -a -vv "$APP" 2>&1 | sed "s|$HOME|~|" | tee -a "$OUT/steps.txt"
say "quarantine flag: $(xattr -p com.apple.quarantine "$APP" 2>/dev/null || echo none)"

say "== settings: learning off"
case $NAME in
  taipo) defaults write $PARENT learningEnabled -bool NO; defaults write $PARENT typingTraceEnabled -bool NO ;;
  mcbopomofo) defaults write $PARENT CheckUpdateAutomatically -bool NO ;;
  apple) d=com.apple.inputmethod.CoreChineseEngineFramework
         defaults write $d AdjustWordFrequencyZhuyin -bool NO; defaults write $d adjustWordFrequency -bool NO ;;
esac

works() { "$TIS" select "$SRC" > /dev/null; sleep 1; [ "$("$TIS" current)" = "$SRC" ]; }
say "== enable and select"
"$TIS" enable com.apple.keylayout.ABC | tee -a "$OUT/steps.txt"  # the runner has only U.S.; {SW} and reset_ime need ABC
[ "$NAME" = apple ] || "$TIS" register "$APP" 2>&1 | sed "s|$HOME|~|" | tee -a "$OUT/steps.txt"
sleep 2
enabled_list() { say "enabled list: $(defaults read com.apple.HIToolbox AppleEnabledInputSources | tr -d ' \n')"; }
ask() { "$TIS" enable "$1" 30 >> "$OUT/enable.txt" 2>&1 & }  # stays running while the dialog is answered
[ "$NAME" = apple ] && "$TIS" enable $PARENT | tee -a "$OUT/steps.txt"
ask $SRC
sleep 8; shot 01-after-enable; windows "after enable"; enabled_list
HOW=none
if works; then HOW="system call only"; else
  say "not selectable yet (current: $("$TIS" current)); pressing Allow in the consent dialog"
  for n in 1 2 3; do
    [ $n = 2 ] && { say "asking again for the bundle"; ask $PARENT; sleep 8; }
    [ $n = 3 ] && { say "asking again for the mode"; ask $SRC; sleep 8; }
    limit 60 osascript tools/accept.applescript 2>&1 | tee -a "$OUT/steps.txt"
    sleep 5; shot "02-after-allow-$n"; enabled_list
    if works; then HOW="system call and Allow pressed in the consent dialog (round $n)"; break; fi
    say "select says: $("$TIS" select "$SRC")"
  done
  windows "after the last Allow"
  killall "System Settings" 2>/dev/null; sleep 2
fi
wait; cat "$OUT/enable.txt" | tee -a "$OUT/steps.txt"
say "enabled by: $HOW; current source: $("$TIS" current)"
"$TIS" list > "$OUT/sources-after.txt"; grep -F "$PARENT" "$OUT/sources-after.txt" | tee -a "$OUT/steps.txt"
[ "$HOW" = none ] && { say "CANNOT SELECT $SRC"; exit 1; }

awk -F'\t' 'NR>1 && $2!="switched" {print $1"\t\t"$4}' rows.tsv > "$OUT/plain.keys.tsv"
awk -F'\t' 'NR>1 && $2=="switched" {print $1"\t\t"$4}' rows.tsv > "$OUT/switched.keys.tsv"
printf 'warm1\t\trup wu0 wu0 fu4cp3cl3\nwarm2\t\trup wu0 wu0 fu4cp3cl3\n' > "$OUT/warm.keys.tsv"
(while :; do for r in "$OUT"/shots/*/*.request; do [ -e "$r" ] && { screencapture -x "${r%.request}.png"; rm -f "$r"; }; done; sleep 0.1; done) &
SHOOTER=$!; trap 'kill $SHOOTER 2>/dev/null' EXIT

reset_ime() {  # select another source first: macOS restarts a selected input method that is killed
  "$TIS" select com.apple.keylayout.ABC > /dev/null
  [ "$NAME" = apple ] && pkill -f "^$APP/Contents/" || pkill -f "$APP/Contents/"
  sleep 2
  [ -n "$DATA" ] && rm -rf "$DATA"
  [ "$NAME" = apple ] && rm -f "$HOME/Library/Dictionaries/DynamicPhraseLexicon_zh_Hant_zhuyin.db"*
  return 0
}
drive() {  # run part [driver options]
  local run=$1 part=$2; shift 2
  say "type $part, run $run, load $(sysctl -n vm.loadavg)"
  limit 400 open -W -n --stderr "$OUT/driver-$part-$run.txt" build/imedrive.app --args --source "$SRC" \
    --rows "$OUT/$part.keys.tsv" --out "$OUT/$part-$run.tsv" "$@" || say "driver $part run $run: open exit $?"
  sed "s|$ROOT|.|g" "$OUT/driver-$part-$run.txt"
}
# A runner is still busy indexing right after it starts: wait for a calm minute, at most 6, and record it either way.
for _ in $(seq 36); do sysctl -n vm.loadavg | awk '{exit !($2 < 4)}' && break; sleep 10; done
say "load before typing: $(sysctl -n vm.loadavg)"
for run in 1 2; do
  reset_ime; mkdir -p "$OUT/shots/run$run"
  drive $run warm
  if [ $run = 1 ]; then
    ps -axo pid,pcpu,rss,command | grep -F "$(basename "$APP")/Contents" | grep -v grep | sed "s|$HOME|~|g" > "$OUT/processes.txt"
  fi
  drive $run plain --shots "$OUT/shots/run$run"
  drive $run switched --switch $SWITCH --shots "$OUT/shots/run$run"
  top -l 2 -n 8 -o cpu -stats pid,command,cpu,mem | tail -9 > "$OUT/top-$run.txt"
done
shot 99-end; windows "end"
[ "$NAME" = taipo ] && log show --last 25m --info --predicate "subsystem == \"$PARENT\"" --style compact | grep -E 'key2text|lexicon loaded|started' > "$OUT/taipo-log.txt"
"$TIS" select com.apple.keylayout.ABC > /dev/null
sed -i '' "s|$ROOT|.|g; s|$HOME|~|g" "$OUT"/*.txt
python3 -I report.py "$OUT" "$NAME" "$HOW" | tee "$OUT/report.md" >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
cat "$OUT/report.md"
