#!/usr/bin/env bash
# Samples GPU, CPU and RAM use every 5 seconds into $OUT/res.csv until
# $OUT/done.txt contains ALLDONE, or until killed (suite.sh does not
# write it: stop the monitor by PID when the suite ends).
#
#   OUT=~/.cache/local-llm-eval/x docs/local-llm/eval/monitor.sh &
#
# Columns: time, model file loaded, GPU busy %, VRAM controller busy %,
# VRAM and GTT used (MiB), GPU power (W), shader clock (MHz), GPU edge
# temperature (C), system CPU % and iowait %, RAM used (MiB), and the
# llama-server resident memory (MiB) and CPU % (100 = one thread).
set -u
OUT=${OUT:?set OUT to the run directory}
D=/sys/class/drm/card1/device # RX 9070; card0 is not it, check lspci if this moves
H=$(echo $D/hwmon/hwmon*)
CSV=$OUT/res.csv
mkdir -p "$OUT"
echo "time,model,gpu_busy,mem_busy,vram_mib,gtt_mib,power_w,sclk_mhz,temp_edge_c,cpu_pct,iowait_pct,ram_used_mib,llama_rss_mib,llama_cpu_pct" > "$CSV"
read -r _ u n s i w x y z _ < /proc/stat
pt=$((u + n + s + i + w + x + y + z)); pi=$i; pw=$w
while ! grep -q ALLDONE "$OUT/done.txt" 2>/dev/null; do
  sleep 5
  read -r _ u n s i w x y z _ < /proc/stat
  t=$((u + n + s + i + w + x + y + z)); dt=$((t - pt))
  cpu=$((dt > 0 ? 100 * (dt - (i - pi) - (w - pw)) / dt : 0))
  io=$((dt > 0 ? 100 * (w - pw) / dt : 0))
  pt=$t; pi=$i; pw=$w
  pid=$(pgrep -n llama-server)
  model=$(tr '\0' ' ' < /proc/"$pid"/cmdline 2>/dev/null | grep -o 'llama-models/[^ ]*' | sed 's|llama-models/||')
  rss=$(awk '/VmRSS/{print int($2/1024)}' /proc/"$pid"/status 2>/dev/null)
  lcpu=$(ps -o %cpu= -p "$pid" 2>/dev/null | tr -d ' ')
  ram=$(free -m | awk '/Mem:/{print $3}')
  echo "$(date +%H:%M:%S),$model,$(cat $D/gpu_busy_percent),$(cat $D/mem_busy_percent),$(($(cat $D/mem_info_vram_used) / 1048576)),$(($(cat $D/mem_info_gtt_used) / 1048576)),$(($(cat "$H"/power1_average 2>/dev/null || echo 0) / 1000000)),$(($(cat "$H"/freq1_input) / 1000000)),$(($(cat "$H"/temp1_input) / 1000)),$cpu,$io,$ram,$rss,$lcpu" >> "$CSV"
done
