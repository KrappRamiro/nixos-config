# monitor-brightness up|down: step external monitor brightness over DDC/CI.
#
# DDC/CI links are slow (each ddcutil call takes 50 to 200 ms) and some are
# fragile: the USB-C to HDMI adapter on the ThinkPad drops about 1 write in
# 12, and once in a while its I2C side stops answering until it is replugged
# (power cycling the monitor does not help, and neither do DPMS or a modeset).
# So:
#
# - Buses come from /sys/class/drm, with no `ddcutil detect` (that probes
#   every bus on every press).
# - The level lives in a state file. A press updates it and shows the OSD at
#   once; only one writer talks to the monitors, and it sends the latest
#   level, so a burst of presses becomes one or two writes.
# - Writes are absolute, and the writer reads the level back at the end of a
#   burst, so a dropped write is corrected instead of drifting.
# - When a monitor stops answering, a notification says so.
#
# The Samsung C49RG9 only answers DDC/CI on its HDMI inputs, not on
# DisplayPort, so brightness control needs the HDMI input.
#
# References:
# - ddcutil: https://www.ddcutil.com/
# - getvcp and setvcp: https://www.ddcutil.com/command_getvcp/ and
#   https://www.ddcutil.com/command_setvcp/
# - amdgpu I2C bus names: https://www.ddcutil.com/amdgpu/
# - Monitor quirks: https://www.ddcutil.com/monitor_notes/ and
#   https://github.com/rockowitz/ddcutil/wiki/Samsung
# - Feature 0x10 (brightness) is defined by VESA MCCS
# - SwayOSD (`swayosd-client --help` documents --custom-progress):
#   https://github.com/ErikReider/SwayOSD

case "${1:-}" in
  up) step=10 ;;
  down) step=-10 ;;
  # Internal: only push the stored level to the monitors
  sync) step="" ;;
  *)
    echo "usage: monitor-brightness up|down" >&2
    exit 2
    ;;
esac

dir="${XDG_RUNTIME_DIR:-/tmp}/monitor-brightness"
mkdir -p "$dir"
target_file="$dir/target"
# The OSD trusts the state file only this long; after that the level is read
# from the monitor again, in case it was changed from its own menu
max_age=120

log() { logger -t monitor-brightness -- "$*" || true; }

# I2C bus numbers of connected external outputs. DisplayPort (also USB-C alt
# mode) exposes its AUX channel as an i2c-N child of the connector, and that
# is the bus DDC/CI answers on ("AMDGPU DM aux hw bus N", see
# https://www.ddcutil.com/amdgpu/). amdgpu also links a `ddc` bus ("AMDGPU DM
# i2c hw bus") to DP connectors: it does not reach the monitor, and DDC/CI
# writes on it left the USB-C adapter unresponsive until replugged. HDMI and
# DVI only have `ddc`. Laptop panels (eDP, LVDS, DSI) have no DDC/CI.
buses() {
  local c d bus
  for c in /sys/class/drm/card*-*; do
    case "$c" in *-eDP-* | *-LVDS-* | *-DSI-* | *-Writeback-*) continue ;; esac
    [ "$(cat "$c/status" 2> /dev/null)" = connected ] || continue
    bus=""
    for d in "$c"/i2c-*; do
      [ -e "$d" ] && bus=$(basename "$d") && break
    done
    if [ -z "$bus" ] && [ -e "$c/ddc" ]; then
      bus=$(basename "$(readlink -f "$c/ddc")")
    fi
    if [ -n "$bus" ]; then echo "${bus#i2c-}"; fi
  done
}

# Current level of one bus, as a percentage, or nothing on failure
read_level() {
  ddcutil --bus "$1" getvcp 10 --terse 2> /dev/null \
    | awk '$1 == "VCP" && $5 > 0 { printf "%d", $4 * 100 / $5 + 0.5 }'
}

set_level() {
  ddcutil --bus "$1" --noverify setvcp 10 "$2" > /dev/null 2>&1
}

notify_dead() {
  # At most one notification a minute
  local stamp="$dir/notified"
  if [ -z "$(find "$stamp" -newermt '60 seconds ago' 2> /dev/null)" ]; then
    touch "$stamp"
    notify-send -u normal -i display-brightness-symbolic \
      "El monitor no responde (DDC/CI)" \
      "Desconectá y volvé a conectar el cable del monitor." || true
  fi
}

mapfile -t bus_list < <(buses)
[ "${#bus_list[@]}" -gt 0 ] || exit 0

if [ -n "$step" ]; then
  # 1. Update the target level, serialized so two quick presses both count
  {
    flock 8
    level=""
    if [ -n "$(find "$target_file" -newermt "$max_age seconds ago" 2> /dev/null)" ]; then
      level=$(cat "$target_file")
    fi
    if [ -z "$level" ]; then
      level=$(read_level "${bus_list[0]}")
      if [ -z "$level" ]; then
        log "bus ${bus_list[0]}: no answer to getvcp"
        notify_dead
        exit 1
      fi
    fi
    level=$((level + step))
    ((level < 0)) && level=0
    ((level > 100)) && level=100
    echo "$level" > "$target_file"
  } 8> "$dir/target.lock"

  if command -v swayosd-client > /dev/null; then
    swayosd-client --custom-progress "$(awk -v l="$level" 'BEGIN { printf "%.2f", l / 100 }')" \
      --custom-icon display-brightness-symbolic > /dev/null 2>&1 &
  fi
fi

# 2. Push the target to the monitors. If a writer is already running it will
# see the new target, so this press is done.
exec 9> "$dir/writer.lock"
flock -n 9 || exit 0

applied=""
while :; do
  want=$(cat "$target_file")
  if [ "$want" = "$applied" ]; then
    # End of a burst: read back, and rewrite if the monitor dropped the
    # write (about 1 in 12 on the ThinkPad's USB-C to HDMI adapter)
    failed=0
    for b in "${bus_list[@]}"; do
      for attempt in 1 2 3 4; do
        sleep 0.1
        got=$(read_level "$b")
        if [ -z "$got" ]; then
          log "bus $b: no answer to getvcp after writing $want"
          failed=1
          break
        fi
        [ "$got" = "$want" ] && break
        if [ "$attempt" = 4 ]; then
          log "bus $b: still $got after writing $want 4 times"
          break
        fi
        log "bus $b: read $got after writing $want, writing again"
        set_level "$b" "$want" || true
      done
    done
    ((failed)) && notify_dead
    # A press may have landed during the read-back
    [ "$(cat "$target_file")" = "$want" ] && break
    continue
  fi
  for b in "${bus_list[@]}"; do
    set_level "$b" "$want" || log "bus $b: setvcp $want failed"
  done
  applied=$want
done

# A press that came between the last check and here found the writer lock
# taken and left its level to this writer: hand it to a new one
exec 9>&-
[ "$(cat "$target_file")" = "$want" ] || exec "$0" sync
