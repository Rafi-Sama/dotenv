#!/usr/bin/env bash
set -u

MODE="${1:---full}"

if [[ "$MODE" == "--bar" ]]; then
  awk '
  BEGIN {
    cpu_total = 0; cpu_idle = 0
    mem_total = 0; mem_avail = 0
    cpu_temp = -1
    gpu_load = -1; gpu_temp = -1; gpu_present = 0
  }
  FILENAME == "/proc/stat" && $1 == "cpu" {
    for (i = 2; i <= NF; i++) cpu_total += $i
    cpu_idle = $5 + $6
    nextfile
  }
  FILENAME == "/proc/meminfo" {
    if ($1 == "MemTotal:") mem_total = $2 * 1024
    else if ($1 == "MemAvailable:") mem_avail = $2 * 1024
  }
  END {
    printf "{\"cpuTotal\":%.0f,\"cpuIdle\":%.0f,\"memTotal\":%.0f,\"memUsed\":%.0f", cpu_total, cpu_idle, mem_total, (mem_total > mem_avail ? mem_total - mem_avail : 0)
  }
  ' /proc/stat /proc/meminfo

  # Fast CPU temp from hwmon
  cpu_temp="-1"
  best_prio=99
  for h in /sys/class/hwmon/hwmon*; do
    [[ -r "$h/name" ]] || continue
    read -r hname < "$h/name" 2>/dev/null || continue
    prio=99
    case "$hname" in
      k10temp|zenpower) prio=1 ;;
      coretemp) prio=2 ;;
      cpu_thermal|soc_thermal|thinkpad) prio=3 ;;
      acpitz) prio=10 ;;
      *) continue ;;
    esac
    if (( prio < best_prio )); then
      for t in "$h"/temp*_input; do
        [[ -r "$t" ]] || continue
        read -r raw < "$t" 2>/dev/null || continue
        if [[ "$raw" =~ ^[0-9]+$ ]] && (( raw > 0 )); then
          cpu_temp=$(( (raw + 500) / 1000 ))
          best_prio=$prio
          break
        fi
      done
    fi
  done

  # Fast GPU load
  gpu_present=0
  gpu_load=-1
  if command -v nvidia-smi >/dev/null 2>&1; then
    out=$(nvidia-smi --query-gpu=utilization.gpu --format=csv,noheader,nounits 2>/dev/null | head -n1)
    if [[ "$out" =~ ^[0-9]+$ ]]; then
      gpu_present=1
      gpu_load="$out"
    fi
  fi
  if (( gpu_present == 0 )); then
    for card in /sys/class/drm/card[0-9]*; do
      [[ "$card" == *-* ]] && continue
      if [[ -r "$card/device/gpu_busy_percent" ]]; then
        read -r g < "$card/device/gpu_busy_percent" 2>/dev/null || g=""
        if [[ "$g" =~ ^[0-9]+$ ]]; then
          gpu_present=1
          gpu_load="$g"
          break
        fi
      fi
    done
  fi

  # Fast network rate
  net_present=0
  net_rx_bps="0"
  net_tx_bps="0"
  net_iface=$(awk 'NR>1 && $2=="00000000" { f=strtonum("0x"$4); if (and(f,1)) { print $7 " " $1 } }' /proc/net/route 2>/dev/null | sort -n | head -n1 | awk '{print $2}')
  if [[ -z "$net_iface" ]]; then
    for nd in /sys/class/net/*; do
      nb="${nd##*/}"
      case "$nb" in lo|docker*|br-*|veth*|virbr*|tun*|tap*) continue ;; esac
      if [[ -r "$nd/operstate" ]] && [[ "$(<"$nd/operstate")" == "up" ]]; then
        net_iface="$nb"
        break
      fi
    done
  fi
  if [[ -n "$net_iface" && -r "/sys/class/net/$net_iface/statistics/rx_bytes" && -r "/sys/class/net/$net_iface/statistics/tx_bytes" ]]; then
    net_present=1
    read -r rx_now < "/sys/class/net/$net_iface/statistics/rx_bytes" 2>/dev/null || rx_now=0
    read -r tx_now < "/sys/class/net/$net_iface/statistics/tx_bytes" 2>/dev/null || tx_now=0
    now_ts="${EPOCHREALTIME:-$(date +%s)}"
    barnet_file="/tmp/omarchy-sysmon-barnet-$(id -u)"
    if [[ -r "$barnet_file" ]]; then
      read -r prev_iface prev_ts prev_rx prev_tx < "$barnet_file" 2>/dev/null || true
      if [[ "${prev_iface:-}" == "$net_iface" ]]; then
        read -r net_rx_bps net_tx_bps < <(awk -v t1="$prev_ts" -v t2="$now_ts" -v r1="$prev_rx" -v r2="$rx_now" -v x1="$prev_tx" -v x2="$tx_now" '
          BEGIN {
            dt = t2 - t1
            rx = (dt >= 0.05 && dt <= 60 && r2 >= r1) ? (r2 - r1) / dt : 0
            tx = (dt >= 0.05 && dt <= 60 && x2 >= x1) ? (x2 - x1) / dt : 0
            printf "%.1f %.1f\n", rx, tx
          }')
      fi
    fi
    printf '%s %s %s %s\n' "$net_iface" "$now_ts" "$rx_now" "$tx_now" > "$barnet_file" 2>/dev/null || true
  fi

  printf ',"cpuTempC":%s,"gpuPresent":%s,"gpuLoad":%s,"netPresent":%s,"netRxBps":%s,"netTxBps":%s}\n' \
    "$cpu_temp" "$( (( gpu_present )) && echo true || echo false )" "$gpu_load" \
    "$( (( net_present )) && echo true || echo false )" "$net_rx_bps" "$net_tx_bps"
  exit 0
fi

exec python3 - "$MODE" <<'PYEOF'
import fcntl
import glob
import json
import os
import re
import shutil
import socket
import struct
import subprocess
import sys
import time

MODE = sys.argv[1] if len(sys.argv) > 1 else "--full"
UID = os.getuid()
PAGE_SIZE = os.sysconf("SC_PAGE_SIZE")
CLK_TCK = os.sysconf("SC_CLK_TCK")


def read_text(path, default=""):
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as f:
            return f.read().strip()
    except OSError:
        return default


def read_int(path, default=-1):
    raw = read_text(path)
    if not raw:
        return default
    try:
        return int(raw.split()[0])
    except ValueError:
        return default


def get_static_info():
    cache_path = f"/tmp/omarchy-sysmon-static-{UID}.json"
    if os.path.exists(cache_path):
        try:
            with open(cache_path, "r", encoding="utf-8") as f:
                cached = json.load(f)
            if time.time() - cached.get("_ts", 0) < 300:
                return cached
        except Exception:
            pass

    hostname = socket.gethostname() or read_text("/etc/hostname", "omarchy")
    omarchy_ver = ""
    try:
        out = subprocess.check_output(["omarchy", "version"], text=True, stderr=subprocess.DEVNULL, timeout=1.5).strip()
        omarchy_ver = re.sub(r"-[0-9]+$", "", out)
    except Exception:
        omarchy_ver = read_text(os.path.expanduser("~/.local/share/omarchy/version"), "")

    cpu_model = "Processor"
    cores = set()
    threads = 0
    for line in read_text("/proc/cpuinfo").splitlines():
        if line.startswith("model name") and cpu_model == "Processor":
            cpu_model = line.split(":", 1)[1].strip()
        elif line.startswith("processor"):
            threads += 1
        elif line.startswith("core id"):
            cores.add(line.split(":", 1)[1].strip())
    phys_cores = len(cores) if cores else max(1, threads)

    data = {
        "_ts": time.time(),
        "hostname": hostname,
        "omarchyVersion": omarchy_ver,
        "cpuModel": cpu_model,
        "cores": phys_cores,
        "threads": max(1, threads),
    }
    try:
        with open(cache_path, "w", encoding="utf-8") as f:
            json.dump(data, f)
    except OSError:
        pass
    return data


def get_cpu_metrics(static_info):
    total_jiffies = 0
    idle_jiffies = 0
    core_jiffies = []
    lines = read_text("/proc/stat").splitlines()
    for line in lines:
        parts = line.split()
        if not parts:
            continue
        if parts[0] == "cpu":
            vals = [int(x) for x in parts[1:] if x.isdigit()]
            total_jiffies = sum(vals)
            idle_jiffies = (vals[3] if len(vals) > 3 else 0) + (vals[4] if len(vals) > 4 else 0)
        elif re.match(r"^cpu\d+$", parts[0]):
            vals = [int(x) for x in parts[1:] if x.isdigit()]
            ctot = sum(vals)
            cidle = (vals[3] if len(vals) > 3 else 0) + (vals[4] if len(vals) > 4 else 0)
            core_jiffies.append((parts[0], ctot, cidle))

    core_loads = []
    if core_jiffies:
        core_state_path = f"/tmp/omarchy-sysmon-cores-{UID}.json"
        prev_cores = {}
        try:
            if os.path.exists(core_state_path):
                with open(core_state_path, "r", encoding="utf-8") as f:
                    prev_cores = json.load(f)
        except Exception:
            prev_cores = {}

        next_cores = {}
        for cname, ctot, cidle in core_jiffies:
            next_cores[cname] = [ctot, cidle]
            pct = 0.0
            prev = prev_cores.get(cname)
            if isinstance(prev, list) and len(prev) == 2:
                dt = ctot - int(prev[0])
                didle = max(0, cidle - int(prev[1]))
                if dt > 0:
                    pct = max(0.0, min(100.0, round(((dt - didle) / dt) * 100.0, 1)))
            core_loads.append(pct)
        try:
            with open(core_state_path, "w", encoding="utf-8") as f:
                json.dump(next_cores, f)
        except OSError:
            pass

    # Average clock in GHz
    freqs = []
    for p in glob.glob("/sys/devices/system/cpu/cpu[0-9]*/cpufreq/scaling_cur_freq"):
        v = read_int(p)
        if v > 0:
            freqs.append(v / 1_000_000.0)
    if not freqs:
        for line in read_text("/proc/cpuinfo").splitlines():
            if line.startswith("cpu MHz"):
                try:
                    freqs.append(float(line.split(":", 1)[1].strip()) / 1000.0)
                except ValueError:
                    pass
    avg_ghz = round(sum(freqs) / len(freqs), 2) if freqs else 0.0

    # Load averages
    load1 = load5 = load15 = 0.0
    load_parts = read_text("/proc/loadavg").split()
    if len(load_parts) >= 3:
        try:
            load1, load5, load15 = float(load_parts[0]), float(load_parts[1]), float(load_parts[2])
        except ValueError:
            pass

    # CPU temperature
    cpu_temp = -1
    best_prio = 99
    prio_map = {"k10temp": 1, "zenpower": 1, "coretemp": 2, "cpu_thermal": 3, "soc_thermal": 3, "thinkpad": 3, "acpitz": 10}
    for h in sorted(glob.glob("/sys/class/hwmon/hwmon*")):
        name = read_text(os.path.join(h, "name"))
        prio = prio_map.get(name, 99)
        if prio >= best_prio:
            continue
        # Prefer Tctl / Tdie / Package id 0 if present
        candidates = []
        for tin in sorted(glob.glob(os.path.join(h, "temp*_input"))):
            val = read_int(tin)
            if val <= 0:
                continue
            lbl_path = tin.replace("_input", "_label")
            lbl = read_text(lbl_path).lower()
            score = 0 if any(k in lbl for k in ("tctl", "tdie", "package")) else 1
            candidates.append((score, round(val / 1000.0)))
        if candidates:
            candidates.sort(key=lambda x: x[0])
            cpu_temp = candidates[0][1]
            best_prio = prio

    return {
        "model": static_info["cpuModel"],
        "cores": static_info["cores"],
        "threads": static_info["threads"],
        "totalJiffies": total_jiffies,
        "idleJiffies": idle_jiffies,
        "coreLoads": core_loads,
        "avgClockGhz": avg_ghz,
        "tempC": cpu_temp,
        "load1": load1,
        "load5": load5,
        "load15": load15,
    }


def get_memory_metrics():
    info = {}
    for line in read_text("/proc/meminfo").splitlines():
        if ":" not in line:
            continue
        k, v = line.split(":", 1)
        parts = v.strip().split()
        if parts and parts[0].isdigit():
            info[k] = int(parts[0]) * 1024

    total = info.get("MemTotal", 0)
    avail = info.get("MemAvailable", info.get("MemFree", 0))
    used = max(0, total - avail)
    cached = info.get("Cached", 0)
    swap_total = info.get("SwapTotal", 0)
    swap_free = info.get("SwapFree", 0)
    swap_used = max(0, swap_total - swap_free)

    zram = {"present": False}
    if os.path.isdir("/sys/block/zram0"):
        mm = read_text("/sys/block/zram0/mm_stat").split()
        disksize = read_int("/sys/block/zram0/disksize", 0)
        algo_raw = read_text("/sys/block/zram0/comp_algorithm", "")
        m = re.search(r"\[([^\]]+)\]", algo_raw)
        algo = m.group(1) if m else (algo_raw.split()[0] if algo_raw else "zstd")
        if len(mm) >= 3 and disksize > 0:
            orig = int(mm[0])
            compr = int(mm[1])
            mem_used = int(mm[2])
            ratio = round(orig / compr, 1) if compr > 0 else 0.0
            zram = {
                "present": True,
                "name": "zram0",
                "algo": algo,
                "diskSizeBytes": disksize,
                "origBytes": orig,
                "comprBytes": compr,
                "memUsedBytes": mem_used,
                "ratio": ratio,
            }

    return {
        "totalBytes": total,
        "availableBytes": avail,
        "usedBytes": used,
        "cachedBytes": cached,
        "swapTotalBytes": swap_total,
        "swapUsedBytes": swap_used,
        "zram": zram,
    }


def block_model_for_source(source):
    dev = re.sub(r"\[.*\]$", "", source)
    if not dev.startswith("/dev/"):
        return ""
    name = os.path.basename(os.path.realpath(dev))
    # nvme0n1p2 -> nvme0n1, sda2 -> sda, mmcblk0p1 -> mmcblk0
    base = re.sub(r"p\d+$", "", name) if re.match(r"^(nvme\d+n\d+|mmcblk\d+)p\d+$", name) else re.sub(r"\d+$", "", name)
    model = read_text(f"/sys/block/{base}/device/model")
    if not model and base.startswith("dm-"):
        slaves = glob.glob(f"/sys/block/{base}/slaves/*")
        if slaves:
            slave_name = os.path.basename(slaves[0])
            slave_base = re.sub(r"p\d+$", "", slave_name) if re.match(r"^(nvme\d+n\d+|mmcblk\d+)p\d+$", slave_name) else re.sub(r"\d+$", "", slave_name)
            model = read_text(f"/sys/block/{slave_base}/device/model")
    return " ".join(model.split())


def get_storage_metrics():
    valid_fs = {"btrfs", "ext4", "xfs", "f2fs", "zfs", "ntfs", "ntfs3", "exfat", "vfat"}
    mounts = []
    for line in read_text("/proc/mounts").splitlines():
        parts = line.split()
        if len(parts) < 3:
            continue
        src, target, fstype = parts[0], parts[1], parts[2]
        if fstype not in valid_fs or not src.startswith("/dev/"):
            continue
        # Decode octal escapes in /proc/mounts
        target = target.replace("\\040", " ")
        mounts.append((target, src, fstype))

    if not mounts:
        return {"mountedCount": 0, "drives": []}

    # Group by underlying device (ignoring subvolume /boot EFI unless alone)
    by_disk = {}
    for target, src, fstype in mounts:
        dev_base = re.sub(r"\[.*\]$", "", src)
        real_dev = os.path.realpath(dev_base)
        dev_name = os.path.basename(real_dev)
        parent = re.sub(r"p\d+$", "", dev_name) if re.match(r"^(nvme\d+n\d+|mmcblk\d+)p\d+$", dev_name) else re.sub(r"\d+$", "", dev_name)
        key = parent or real_dev
        by_disk.setdefault(key, []).append((target, src, fstype))

    drives = []
    for key, entries in by_disk.items():
        # Prefer "/" if present on this disk, otherwise non-/boot primary mount
        entries_sorted = sorted(entries, key=lambda e: (0 if e[0] == "/" else (2 if e[0].startswith("/boot") else 1), len(e[0])))
        primary_target, primary_src, primary_fs = entries_sorted[0]
        if primary_target.startswith("/boot") and len(by_disk) > 1:
            continue
        try:
            st = os.statvfs(primary_target)
        except OSError:
            continue
        total = st.f_blocks * st.f_frsize
        free = st.f_bavail * st.f_frsize
        used = max(0, (st.f_blocks - st.f_bfree) * st.f_frsize)
        if total <= 0:
            continue
        used_pct = round((used / total) * 100)
        extra_mounts = max(0, len([e for e in entries if e[0] != primary_target and not e[0].startswith("/boot")]))
        drives.append({
            "mount": primary_target,
            "model": block_model_for_source(primary_src) or key,
            "fstype": primary_fs,
            "totalBytes": total,
            "freeBytes": free,
            "usedBytes": used,
            "usedPercent": used_pct,
            "extraMounts": extra_mounts,
        })

    drives.sort(key=lambda d: (0 if d["mount"] == "/" else 1, d["mount"]))
    return {"mountedCount": len(drives), "drives": drives}


def get_gpu_metrics():
    # 1. Try NVIDIA
    if shutil.which("nvidia-smi"):
        try:
            out = subprocess.check_output(
                ["nvidia-smi", "--query-gpu=name,utilization.gpu,temperature.gpu,memory.used,memory.total,power.draw,driver_version,clocks.current.graphics,clocks.max.graphics", "--format=csv,noheader,nounits"],
                text=True, stderr=subprocess.DEVNULL, timeout=1.5
            ).strip()
            if out:
                line = out.splitlines()[0]
                parts = [p.strip() for p in line.split(",")]
                if len(parts) >= 7:
                    def fnum(s, fallback=-1):
                        try:
                            return float(s)
                        except ValueError:
                            return fallback
                    cur_clk = round(fnum(parts[7], -1)) if len(parts) > 7 else -1
                    max_clk = round(fnum(parts[8], -1)) if len(parts) > 8 else -1
                    return {
                        "present": True,
                        "name": parts[0],
                        "loadPercent": round(fnum(parts[1], 0)),
                        "tempC": round(fnum(parts[2], -1)),
                        "vramUsedBytes": int(fnum(parts[3], 0) * 1024 * 1024),
                        "vramTotalBytes": int(fnum(parts[4], 0) * 1024 * 1024),
                        "powerW": round(fnum(parts[5], -1)),
                        "clockMhz": cur_clk,
                        "maxClockMhz": max_clk,
                        "driver": "nvidia",
                    }
        except Exception:
            pass

    # 2. Try sysfs DRM (AMD amdgpu / Intel)
    for card in sorted(glob.glob("/sys/class/drm/card[0-9]*")):
        if "-" in os.path.basename(card):
            continue
        dev_dir = os.path.join(card, "device")
        driver_link = os.path.join(dev_dir, "driver")
        driver = os.path.basename(os.path.realpath(driver_link)) if os.path.exists(driver_link) else ""
        if driver not in ("amdgpu", "i915", "xe"):
            continue

        load = read_int(os.path.join(dev_dir, "gpu_busy_percent"), -1)
        vram_used = read_int(os.path.join(dev_dir, "mem_info_vram_used"), 0)
        vram_total = read_int(os.path.join(dev_dir, "mem_info_vram_total"), 0)

        temp_c = -1
        power_w = -1
        clock_mhz = -1
        max_clock_mhz = -1

        for h in glob.glob(os.path.join(dev_dir, "hwmon/hwmon*")):
            t = read_int(os.path.join(h, "temp1_input"))
            if t > 0:
                temp_c = round(t / 1000.0)
            pw = read_int(os.path.join(h, "power1_average"))
            if pw < 0:
                pw = read_int(os.path.join(h, "power1_input"))
            if pw >= 0:
                power_w = round(pw / 1_000_000.0)
            fq = read_int(os.path.join(h, "freq1_input"))
            if fq > 0:
                clock_mhz = round(fq / 1_000_000.0)
            break

        # AMD pp_dpm_sclk gives current (*) and max MHz states
        sclk_raw = read_text(os.path.join(dev_dir, "pp_dpm_sclk"))
        if sclk_raw:
            freqs_mhz = []
            active_mhz = -1
            for sline in sclk_raw.splitlines():
                m = re.search(r"(\d+)\s*mhz", sline, re.IGNORECASE)
                if m:
                    val_mhz = int(m.group(1))
                    freqs_mhz.append(val_mhz)
                    if "*" in sline:
                        active_mhz = val_mhz
            if active_mhz >= 0:
                clock_mhz = active_mhz
            if freqs_mhz:
                max_clock_mhz = max(freqs_mhz)
        elif driver in ("i915", "xe"):
            cur_intel = read_int(os.path.join(card, "gt_cur_freq_mhz"))
            if cur_intel < 0:
                cur_intel = read_int(os.path.join(card, "gt/gt0/rps_cur_freq_mhz"))
            max_intel = read_int(os.path.join(card, "gt_max_freq_mhz"))
            if max_intel < 0:
                max_intel = read_int(os.path.join(card, "gt/gt0/rps_max_freq_mhz"))
            if cur_intel > 0:
                clock_mhz = cur_intel
            if max_intel > 0:
                max_clock_mhz = max_intel

        # Clean marketing GPU name cached by PCI slot
        uevent = read_text(os.path.join(dev_dir, "uevent"))
        slot_m = re.search(r"PCI_SLOT_NAME=([^\s]+)", uevent)
        slot = slot_m.group(1) if slot_m else os.path.basename(card)
        gpu_cache = f"/tmp/omarchy-sysmon-gpu-{UID}-{slot}.txt"
        gpu_name = read_text(gpu_cache)
        if not gpu_name and slot_m and shutil.which("lspci"):
            try:
                lout = subprocess.check_output(["lspci", "-mm", "-s", slot], text=True, stderr=subprocess.DEVNULL, timeout=1.5).strip()
                fields = re.findall(r'"([^"]*)"', lout)
                if len(fields) >= 3:
                    vendor, device = fields[1], fields[2]
                    if "AMD" in vendor:
                        inner = re.search(r"\[([^\]]+)\]", device)
                        if inner:
                            gpu_name = "AMD " + inner.group(1).split("/")[0].strip()
                        else:
                            gpu_name = "AMD " + device.strip()
                    elif "Intel" in vendor:
                        gpu_name = "Intel " + device
                    elif "NVIDIA" in vendor:
                        gpu_name = "NVIDIA " + device
                    else:
                        gpu_name = device
                    with open(gpu_cache, "w", encoding="utf-8") as f:
                        f.write(gpu_name)
            except Exception:
                pass
        if not gpu_name:
            gpu_name = "AMD Radeon Graphics" if driver == "amdgpu" else ("Intel Graphics" if driver in ("i915", "xe") else "GPU")

        return {
            "present": True,
            "name": gpu_name,
            "loadPercent": max(0, load) if load >= 0 else 0,
            "tempC": temp_c,
            "vramUsedBytes": max(0, vram_used),
            "vramTotalBytes": max(0, vram_total),
            "powerW": power_w,
            "clockMhz": clock_mhz,
            "maxClockMhz": max_clock_mhz,
            "driver": driver,
        }

    return {"present": False}


def get_thermal_metrics():
    nvme_temp = -1
    fan_rpm = -1
    nvme_candidates = []
    fan_candidates = []

    for h in sorted(glob.glob("/sys/class/hwmon/hwmon*")):
        hname = read_text(os.path.join(h, "name"))
        if hname == "nvme":
            for tin in sorted(glob.glob(os.path.join(h, "temp*_input"))):
                val = read_int(tin)
                if val > 0:
                    lbl = read_text(tin.replace("_input", "_label")).lower()
                    score = 0 if "composite" in lbl else 1
                    nvme_candidates.append((score, round(val / 1000.0)))
        for fin in sorted(glob.glob(os.path.join(h, "fan*_input"))):
            fval = read_int(fin)
            if fval >= 0:
                fan_candidates.append(fval)

    if nvme_candidates:
        nvme_candidates.sort(key=lambda x: x[0])
        nvme_temp = nvme_candidates[0][1]
    if fan_candidates:
        nonzero = [f for f in fan_candidates if f > 0]
        fan_rpm = max(nonzero) if nonzero else fan_candidates[0]

    return {
        "nvmeTempC": nvme_temp,
        "fanRpm": fan_rpm,
    }


def get_network_metrics():
    routes = []
    for line in read_text("/proc/net/route").splitlines()[1:]:
        parts = line.split()
        if len(parts) >= 7:
            iface, dest, flags_hex, metric = parts[0], parts[1], parts[3], parts[6]
            try:
                flags = int(flags_hex, 16)
                m = int(metric)
            except ValueError:
                continue
            if dest == "00000000" and (flags & 1):
                routes.append((m, iface))

    iface = ""
    if routes:
        routes.sort(key=lambda r: r[0])
        iface = routes[0][1]
    else:
        skip_prefixes = ("lo", "docker", "br-", "veth", "virbr", "tun", "tap")
        for net_dir in sorted(glob.glob("/sys/class/net/*")):
            name = os.path.basename(net_dir)
            if any(name == p or name.startswith(p) for p in skip_prefixes):
                continue
            if read_text(os.path.join(net_dir, "operstate")) == "up":
                iface = name
                break

    if not iface:
        return {"present": False, "iface": "", "ip": "", "rxBytes": 0, "txBytes": 0, "rxBps": 0.0, "txBps": 0.0}

    ip_addr = ""
    try:
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        try:
            packed = fcntl.ioctl(sock.fileno(), 0x8915, struct.pack("256s", iface[:15].encode()))
            ip_addr = socket.inet_ntoa(packed[20:24])
        finally:
            sock.close()
    except OSError:
        pass

    rx_bytes = max(0, read_int(f"/sys/class/net/{iface}/statistics/rx_bytes", 0))
    tx_bytes = max(0, read_int(f"/sys/class/net/{iface}/statistics/tx_bytes", 0))

    now = time.monotonic()
    rx_bps = 0.0
    tx_bps = 0.0
    net_state_path = f"/tmp/omarchy-sysmon-net-{UID}.json"
    if os.path.exists(net_state_path):
        try:
            with open(net_state_path, "r", encoding="utf-8") as f:
                prev = json.load(f)
            if prev.get("iface") == iface:
                dt = now - float(prev.get("ts", 0))
                if 0.05 <= dt <= 60.0:
                    drx = rx_bytes - int(prev.get("rx", rx_bytes))
                    dtx = tx_bytes - int(prev.get("tx", tx_bytes))
                    if drx >= 0:
                        rx_bps = round(drx / dt, 1)
                    if dtx >= 0:
                        tx_bps = round(dtx / dt, 1)
        except Exception:
            pass

    try:
        with open(net_state_path, "w", encoding="utf-8") as f:
            json.dump({"iface": iface, "ts": now, "rx": rx_bytes, "tx": tx_bytes}, f)
    except OSError:
        pass

    return {
        "present": True,
        "iface": iface,
        "ip": ip_addr,
        "rxBytes": rx_bytes,
        "txBytes": tx_bytes,
        "rxBps": rx_bps,
        "txBps": tx_bps,
    }


def normalize_proc_name(pid, comm):
    name = comm
    # Resolve full binary name for truncated comms or browser/Electron helper names
    helper_comms = {
        "Isolated Web Co", "Web Content", "WebExtensions", "Privileged Cont",
        "RDD Process", "Socket Process", "Utility Process", "chrome_crashpad",
        "electron", "node-MainThread",
    }
    if len(comm) >= 15 or comm in helper_comms or " " in comm:
        try:
            exe = os.readlink(f"/proc/{pid}/exe")
            base = os.path.basename(exe.split(" (deleted)")[0])
            if base and base not in ("ld-linux-x86-64.so.2", "python3", "python", "node", "bash", "sh"):
                name = base
        except OSError:
            pass
    if name in ("code", "code-oss", "code-insiders"):
        return "VSCode"
    if name.startswith("firefox"):
        return "firefox"
    return name


CRITICAL_PROCS = {
    "systemd", "systemd-journal", "systemd-journald", "systemd-udevd",
    "systemd-logind", "systemd-resolve", "systemd-resolved", "systemd-oomd",
    "systemd-timesyn", "systemd-timesyncd", "dbus-daemon", "dbus-broker",
    "sddm", "sddm-helper", "uwsm", "hyprland", "xwayland", "quickshell",
    "polkitd", "gnome-keyring-daemon", "xdg-desktop-portal",
    "xdg-desktop-portal-hyprland", "xdg-desktop-portal-gtk",
}

SERVICE_PROCS = {
    "networkmanager", "wpa_supplicant", "bluetoothd", "bt-agent",
    "pipewire", "pipewire-pulse", "wireplumber", "upowerd", "udisksd",
    "power-profiles-daemon", "power-profiles-", "cupsd", "dockerd",
    "containerd", "containerd-shim", "docker-proxy", "dconf-service",
    "gvfsd", "gvfsd-fuse", "gvfsd-metadata", "gvfs-udisks2-volume-monitor",
    "gvfs-mtp-volume-monitor", "at-spi-bus-launcher", "at-spi2-registryd",
    "xdg-document-portal", "xdg-permission-store", "fcitx5",
}


def classify_process(name, pid, proc_uid):
    low = name.lower()
    if pid <= 2 or low in CRITICAL_PROCS:
        return "critical"
    if low in SERVICE_PROCS or proc_uid != UID:
        return "service"
    return "user"


def collect_all_processes(total_jiffies):
    state_path = f"/tmp/omarchy-sysmon-proc-{UID}.json"
    prev_ticks = {}
    prev_total = 0
    if os.path.exists(state_path):
        try:
            with open(state_path, "r", encoding="utf-8") as f:
                st = json.load(f)
            prev_total = st.get("total", 0)
            prev_ticks = st.get("procs", {})
        except Exception:
            pass

    delta_total = total_jiffies - prev_total
    curr_ticks = {}
    procs = []

    for entry in os.scandir("/proc"):
        if not entry.name.isdigit():
            continue
        pid = entry.name
        try:
            proc_uid = entry.stat().st_uid
            with open(f"/proc/{pid}/stat", "r", encoding="utf-8", errors="replace") as f:
                stat_raw = f.read()
            rparen = stat_raw.rfind(")")
            if rparen < 0:
                continue
            lparen = stat_raw.find("(")
            comm = stat_raw[lparen + 1:rparen]
            rest = stat_raw[rparen + 2:].split()
            if len(rest) < 22:
                continue
            state_ch = rest[0]
            ppid = int(rest[1])
            utime = int(rest[11])
            stime = int(rest[12])
            rss_pages = int(rest[21])
            proc_ticks = utime + stime
            rss_bytes = rss_pages * PAGE_SIZE
            # Skip kernel threads
            if ppid == 2 or int(pid) == 2 or (rss_bytes <= 0 and proc_ticks == 0):
                continue

            curr_ticks[pid] = proc_ticks
            cpu_pct = 0.0
            if delta_total > 0 and pid in prev_ticks:
                dt = proc_ticks - prev_ticks[pid]
                if dt >= 0:
                    cpu_pct = round((dt / delta_total) * 100.0, 1)

            procs.append({
                "pid": int(pid),
                "ppid": ppid,
                "uid": proc_uid,
                "state": state_ch,
                "comm": comm,
                "cpu": min(100.0, cpu_pct),
                "rssBytes": rss_bytes,
            })
        except (OSError, ValueError, IndexError):
            continue

    try:
        with open(state_path, "w", encoding="utf-8") as f:
            json.dump({"total": total_jiffies, "procs": curr_ticks}, f)
    except OSError:
        pass

    return procs


def get_processes(total_jiffies):
    procs = collect_all_processes(total_jiffies)
    by_ram = sorted(procs, key=lambda p: p["rssBytes"], reverse=True)[:60]
    by_cpu = sorted(procs, key=lambda p: p["cpu"], reverse=True)[:60]
    seen = set()
    merged = []
    for p in by_ram + by_cpu:
        if p["pid"] not in seen:
            seen.add(p["pid"])
            merged.append({
                "pid": p["pid"],
                "name": normalize_proc_name(str(p["pid"]), p["comm"]),
                "cpu": p["cpu"],
                "rssBytes": p["rssBytes"],
            })
    return merged


def get_tasks_payload(total_jiffies, mem_info):
    procs = collect_all_processes(total_jiffies)
    # Build children map so we can attribute child processes to GUI app PIDs
    children_map = {}
    proc_by_pid = {}
    for p in procs:
        proc_by_pid[p["pid"]] = p
        children_map.setdefault(p["ppid"], []).append(p["pid"])

    # Normalize top processes (skip tiny <256KB zero-CPU noise or keep top 150)
    procs_sorted = sorted(procs, key=lambda p: (p["rssBytes"], p["cpu"]), reverse=True)[:160]
    norm_procs = []
    procs_by_name_lower = {}
    for p in procs_sorted:
        name = normalize_proc_name(str(p["pid"]), p["comm"])
        risk = classify_process(name, p["pid"], p["uid"])
        owned = (p["uid"] == UID)
        item = {
            "pid": p["pid"],
            "ppid": p["ppid"],
            "name": name,
            "state": p["state"],
            "risk": risk,
            "owned": owned,
            "cpu": p["cpu"],
            "rssBytes": p["rssBytes"],
        }
        norm_procs.append(item)
        procs_by_name_lower.setdefault(name.lower(), []).append(item)

    # Collect running GUI apps from Hyprland
    apps = []
    if shutil.which("hyprctl"):
        try:
            out = subprocess.check_output(["hyprctl", "clients", "-j"], text=True, stderr=subprocess.DEVNULL, timeout=1.0)
            clients = json.loads(out)
            if isinstance(clients, list):
                by_class = {}
                for c in clients:
                    cls = str(c.get("class") or c.get("initialClass") or "").strip()
                    if not cls:
                        continue
                    grp = by_class.setdefault(cls, {
                        "class": cls,
                        "titles": [],
                        "winPids": set(),
                        "addresses": [],
                        "workspaces": set(),
                    })
                    title = str(c.get("title") or "").strip()
                    if title and title not in grp["titles"]:
                        grp["titles"].append(title)
                    wpid = int(c.get("pid") or 0)
                    if wpid > 0:
                        grp["winPids"].add(wpid)
                    addr = str(c.get("address") or "")
                    if addr:
                        grp["addresses"].append(addr)
                    ws = c.get("workspace", {})
                    if isinstance(ws, dict) and ws.get("id") is not None:
                        grp["workspaces"].add(int(ws["id"]))

                for cls, grp in by_class.items():
                    # Expand PIDs via process tree + matching process name
                    app_pids = set()
                    queue = list(grp["winPids"])
                    while queue:
                        cur = queue.pop()
                        if cur in app_pids:
                            continue
                        if cur in proc_by_pid:
                            app_pids.add(cur)
                        for ch in children_map.get(cur, []):
                            if ch not in app_pids:
                                queue.append(ch)
                    cls_key = cls.lower()
                    for p in procs_by_name_lower.get(cls_key, []):
                        app_pids.add(p["pid"])

                    cpu_sum = round(sum(proc_by_pid[pid]["cpu"] for pid in app_pids if pid in proc_by_pid), 1)
                    rss_sum = sum(proc_by_pid[pid]["rssBytes"] for pid in app_pids if pid in proc_by_pid)
                    # Fallback if window pid wasn't in our scanned map
                    if not app_pids:
                        app_pids = set(grp["winPids"])

                    display_name = cls
                    if cls_key == "antigravity-ide":
                        display_name = "Antigravity IDE"
                    elif cls_key == "org.omarchy.agent":
                        display_name = grp["titles"][0] if grp["titles"] else "Omarchy Agent"
                    elif cls_key in ("code", "code-oss"):
                        display_name = "VSCode"

                    apps.append({
                        "name": display_name,
                        "appClass": cls,
                        "title": grp["titles"][0] if grp["titles"] else display_name,
                        "windowCount": len(grp["addresses"]),
                        "address": grp["addresses"][0] if grp["addresses"] else "",
                        "pids": sorted(app_pids),
                        "processCount": len(app_pids),
                        "cpu": min(100.0, cpu_sum),
                        "rssBytes": rss_sum,
                    })
        except Exception:
            pass

    apps.sort(key=lambda a: (a["rssBytes"], a["cpu"]), reverse=True)
    return {
        "apps": apps,
        "processes": norm_procs,
        "memTotalBytes": mem_info["totalBytes"],
        "memUsedBytes": mem_info["usedBytes"],
    }


static_info = get_static_info()
cpu = get_cpu_metrics(static_info)
mem = get_memory_metrics()

if MODE == "--tasks":
    tasks_data = get_tasks_payload(cpu["totalJiffies"], mem)
    tasks_data["cpuTotal"] = cpu["totalJiffies"]
    tasks_data["cpuIdle"] = cpu["idleJiffies"]
    print(json.dumps(tasks_data, separators=(",", ":")))
    sys.exit(0)

uptime_raw = read_text("/proc/uptime").split()
uptime_sec = int(float(uptime_raw[0])) if uptime_raw else 0

payload = {
    "hostname": static_info["hostname"],
    "omarchyVersion": static_info["omarchyVersion"],
    "uptimeSec": uptime_sec,
    "cpu": cpu,
    "memory": mem,
    "storage": get_storage_metrics(),
    "gpu": get_gpu_metrics(),
    "thermals": get_thermal_metrics(),
    "network": get_network_metrics(),
    "processes": get_processes(cpu["totalJiffies"]),
}
print(json.dumps(payload, separators=(",", ":")))
PYEOF
