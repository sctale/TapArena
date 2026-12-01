#!/usr/bin/env bash
# TapArena 性能/温控测量脚本（4.43 起）。
# 用法（Git Bash）：bash tools/perf/measure.sh [秒数=900] [输出目录]
# 步骤：手动启动游戏并进入 5v5 对局后运行；脚本只做采样，不动游戏。
# 依赖：adb（PATH 或 ADB=/path/adb）；需要 ANDROID_ADB_SERVER_PORT 时自行 export。
set -u
DUR=${1:-900}
OUT=${2:-"shots/perf-$(date +%Y%m%d-%H%M%S)"}
PKG=${PKG:-com.sctale.taparena}
ADB=${ADB:-adb}
mkdir -p "$OUT"

echo "[measure] package=$PKG duration=${DUR}s out=$OUT"
"$ADB" shell dumpsys battery > "$OUT/battery_before.txt" 2>&1
"$ADB" shell dumpsys thermalservice > "$OUT/thermal_before.txt" 2>&1
"$ADB" logcat -c
"$ADB" logcat -v time -s godot:V > "$OUT/godot_live.log" 2>&1 &
LOG_PID=$!

n=$((DUR / 60))
for i in $(seq 1 "$n"); do
	sleep 60
	"$ADB" shell dumpsys thermalservice > "$OUT/thermal_$i.txt" 2>&1
	{
		echo "== minute $i =="
		"$ADB" shell dumpsys battery | grep -Ei "level|temperature|current now|status"
	} >> "$OUT/battery_series.txt" 2>&1
	echo "[measure] minute $i / $n"
done

kill "$LOG_PID" 2>/dev/null
wait "$LOG_PID" 2>/dev/null
"$ADB" logcat -d -s godot:V > "$OUT/godot_full.log" 2>&1
"$ADB" shell dumpsys gfxinfo "$PKG" framestats > "$OUT/gfxinfo.txt" 2>&1
"$ADB" shell dumpsys battery > "$OUT/battery_after.txt" 2>&1
"$ADB" shell dumpsys thermalservice > "$OUT/thermal_after.txt" 2>&1

echo "[measure] 完成："
echo "  - $OUT/thermal_before.txt vs thermal_after.txt（温控档位/温度）"
echo "  - $OUT/battery_before.txt vs battery_after.txt（温度/电量/电流）"
echo "  - $OUT/godot_full.log 里的 [PERF] 行（fps/p95/draws/fx/scale）"
echo "  - $OUT/gfxinfo.txt（帧时分布）"
