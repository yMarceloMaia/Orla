"""Sample machine-wide Linux counters and the CPU temperature sensor."""

import json
import time
from collections import defaultdict
from pathlib import Path


PROC = Path("/proc")
HWMON = Path("/sys/class/hwmon")
THERMAL = Path("/sys/class/thermal")


def read(path):
    try:
        return path.read_text().strip()
    except OSError:
        return ""


def cpu_counters():
    try:
        with (PROC / "stat").open() as source:
            fields = source.readline().split()
        if len(fields) >= 9 and fields[0] == "cpu":
            # Guest and guest_nice are already included in user and nice.
            return tuple(map(int, fields[1:9]))
    except (OSError, ValueError):
        pass
    return None


def cpu_load(previous, current):
    if previous is None or current is None:
        return None
    # Linux iowait may decrease. Clamp that bucket independently.
    deltas = [max(0, new - old) for old, new in zip(previous, current)]
    total = sum(deltas)
    return 100 * (total - deltas[3] - deltas[4]) / total if total else None


def memory_usage():
    fields = {}
    for line in read(PROC / "meminfo").splitlines():
        key, _, value = line.partition(":")
        if key in ("MemTotal", "MemAvailable", "SwapTotal", "SwapFree"):
            try:
                fields[key] = int(value.split()[0])
            except (IndexError, ValueError):
                continue

    def usage(total_key, available_key):
        total, available = fields.get(total_key), fields.get(available_key)
        if total is None or available is None:
            return None
        return {"used": max(0, min(total, total - available)) * 1024, "total": total * 1024}

    return usage("MemTotal", "MemAvailable"), usage("SwapTotal", "SwapFree")


def temperature_sensors():
    groups = defaultdict(list)
    for device in HWMON.glob("hwmon*"):
        name = read(device / "name").lower().replace("-", "_")
        if name not in ("coretemp", "k10temp", "zenpower", "cpu_thermal", "x86_pkg_temp"):
            continue
        for path in device.glob("temp*_input"):
            label = read(path.with_name(path.name.replace("_input", "_label"))).lower()
            if label.startswith("package") or label == "tdie":
                groups[0].append((path, "CPU package"))
            elif label.startswith("core"):
                groups[1].append((path, "Hottest CPU core"))
            elif label == "tctl":
                groups[2].append((path, "CPU control sensor (Tctl)"))
            elif path.name == "temp1_input":
                groups[3].append((path, "CPU sensor"))
    for zone in THERMAL.glob("thermal_zone*"):
        kind = read(zone / "type").lower().replace("-", "_")
        if kind in ("cpu_thermal", "cpu", "x86_pkg_temp", "soc_thermal"):
            groups[4].append((zone / "temp", "SoC sensor" if kind == "soc_thermal" else "CPU thermal zone"))
    return [groups[priority] for priority in sorted(groups)]


def cpu_temperature(groups):
    for group in groups:
        readings = []
        for path, source in group:
            try:
                value = int(read(path)) / 1000
            except ValueError:
                continue
            if -20 <= value <= 150:
                readings.append((value, source))
        if readings:
            value, source = max(readings)
            return {"celsius": value, "source": source}
    return None


def main():
    previous = None
    sensors = []
    refresh_sensors_at = 0
    while True:
        now = time.monotonic()
        if now >= refresh_sensors_at:
            sensors = temperature_sensors()
            refresh_sensors_at = now + 30
        current = cpu_counters()
        ram, swap = memory_usage()
        print(json.dumps({
            "cpu": cpu_load(previous, current),
            "ram": ram,
            "swap": swap,
            "temperature": cpu_temperature(sensors),
        }), flush=True)
        previous = current
        time.sleep(2)


if __name__ == "__main__":
    try:
        main()
    except BrokenPipeError:
        pass
