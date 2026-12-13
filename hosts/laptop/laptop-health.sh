# No background polling. Only read SMART for the controller backing disk-main-root.
if [[ "${1:-}" == --ssd ]]; then
    part=$(readlink -e /dev/disk/by-partlabel/disk-main-root)
    [[ $part =~ ^/dev/(nvme[0-9]+)n[0-9]+p[0-9]+$ ]] || exit 1
    ctrl=${BASH_REMATCH[1]}
    [[ $(<"/sys/class/nvme/$ctrl/model") =~ ^X15[[:space:]]SSD[[:space:]]256GB[[:space:]]*$ ]] ||
        { echo 'Unexpected system disk. Skipping SMART.' >&2; exit 1; }
    exec smartctl -A -l error,8 "/dev/$ctrl"
fi
if [[ $# -ne 0 ]]; then
    echo 'Usage: laptop-health | sudo laptop-health --ssd' >&2
    exit 2
fi
throttle=/sys/devices/system/cpu/cpu0/thermal_throttle/package_throttle_total_time_ms
for path in /sys/class/hwmon/hwmon*; do
    if [[ $(<"$path/name") == coretemp && -r "$path/temp1_input" ]]; then
        start=$(<"$throttle")
        peak=0
        for ((i=0; i<50; ++i)); do
            temp=$(<"$path/temp1_input")
            if (( temp > peak )); then peak=$temp; fi
            sleep 0.2
        done
        end=$(<"$throttle")
        printf 'CPU 10s peak: %s C, additional thermal throttling: %s ms\n' "$((peak/1000))" "$((end-start))"
        break
    fi
done
if [[ -d /sys/class/net/wlp14s0 ]]; then
    iw dev wlp14s0 get power_save || :
    iw dev wlp14s0 link | grep -E 'signal:|freq:|bitrate:|Not connected' || :
fi
for path in /sys/fs/btrfs/*/devinfo/*/error_stats; do
    if [[ -r "$path" ]]; then cat "$path"; fi
done
