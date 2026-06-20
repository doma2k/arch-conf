#!/usr/bin/env bash
# On-screen feedback for volume/brightness/mic — applies the change AND shows a
# progress bar via notify-send + mako (reuses our notification daemon instead of
# a separate OSD daemon like swayosd). Bound to the media/brightness keys in the
# Sway config. Needs: libnotify (notify-send), wireplumber (wpctl), brightnessctl.
set -euo pipefail

SINK="@DEFAULT_AUDIO_SINK@"
SOURCE="@DEFAULT_AUDIO_SOURCE@"
STEP="5%"

# notify <tag> <text> <value 0-100> <icon>
# x-canonical-private-synchronous: mako replaces the prior toast (same tag)
# instead of stacking on repeated key presses; int:value draws the progress bar.
notify() {
  notify-send -t 1000 \
    -h "string:x-canonical-private-synchronous:$1" \
    -h "int:value:$3" -i "$4" "$2"
}

show_volume() {
  local out pct
  out=$(wpctl get-volume "$SINK")              # "Volume: 0.45" [+ " [MUTED]"]
  pct=$(awk '{printf "%d", $2 * 100}' <<<"$out")
  if grep -q MUTED <<<"$out"; then
    notify volume "Muted" "$pct" audio-volume-muted
  else
    notify volume "Volume ${pct}%" "$pct" audio-volume-high
  fi
}

show_brightness() {
  local pct
  pct=$(( $(brightnessctl get) * 100 / $(brightnessctl max) ))
  notify brightness "Brightness ${pct}%" "$pct" display-brightness
}

case "${1:-}" in
  vol-up)      wpctl set-volume -l 1.0 "$SINK" "${STEP}+"; show_volume ;;
  vol-down)    wpctl set-volume "$SINK" "${STEP}-";        show_volume ;;
  vol-mute)    wpctl set-mute "$SINK" toggle;              show_volume ;;
  mic-mute)
    wpctl set-mute "$SOURCE" toggle
    if wpctl get-volume "$SOURCE" | grep -q MUTED; then
      notify mic "Mic muted" 0 microphone-sensitivity-muted
    else
      notify mic "Mic on" 100 microphone-sensitivity-high
    fi ;;
  bright-up)   brightnessctl set "${STEP}+" >/dev/null; show_brightness ;;
  bright-down) brightnessctl set "${STEP}-" >/dev/null; show_brightness ;;
  *) echo "usage: osd.sh {vol-up|vol-down|vol-mute|mic-mute|bright-up|bright-down}" >&2; exit 1 ;;
esac
