#!/usr/bin/env python3
"""
Non-blocking GPU, capability, and power-state probe for ZenkaiPop Live Wallpaper Engine.

Modes:
  gpu_probe.py            Full hardware + capability + power detection (JSON)
  gpu_probe.py --power    Lightweight power & utilization poll only (JSON)
  gpu_probe.py --test ... Run a short mpv capability/renderer verification test (JSON)

Safety & hybrid-laptop rules:
  - Never wakes a suspended GPU: checks sysfs runtime_status BEFORE calling nvidia-smi.
  - Never modifies sysfs power settings or kernel parameters.
  - Validates PCI IDs and DRM device paths strictly.
"""

from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Any

PCI_RE = re.compile(r"^[0-9a-fA-F]{4}:[0-9a-fA-F]{2}:[0-9a-fA-F]{2}\.[0-7]$")
RENDER_RE = re.compile(r"^/dev/dri/renderD\d+$")

VENDOR_NAMES = {
    "0x8086": "Intel",
    "0x10de": "NVIDIA",
    "0x1002": "AMD",
    "0x1022": "AMD",
}


def run_cmd(args: list[str], timeout: float = 4.0, env: dict[str, str] | None = None) -> tuple[int, str, str]:
    try:
        proc = subprocess.run(
            args,
            capture_output=True,
            text=True,
            timeout=timeout,
            env=env,
            check=False,
        )
        return proc.returncode, proc.stdout or "", proc.stderr or ""
    except (OSError, subprocess.TimeoutExpired) as exc:
        return 127, "", str(exc)


def read_text(path: Path) -> str:
    try:
        return path.read_text(encoding="utf-8", errors="replace").strip()
    except OSError:
        return ""


def parse_lspci_names() -> dict[str, dict[str, str]]:
    if not shutil.which("lspci"):
        return {}
    rc, out, _ = run_cmd(["lspci", "-D", "-mm", "-nn"], timeout=3.0)
    if rc != 0:
        return {}
    info: dict[str, dict[str, str]] = {}
    for line in out.splitlines():
        # Format: 0000:00:02.0 "VGA compatible controller [0300]" "Intel Corporation [8086]" "Raptor Lake-P [UHD Graphics] [8086:a7a8]" ...
        parts = re.findall(r'^(\S+)\s+"([^"]*)"\s+"([^"]*)"\s+"([^"]*)"', line)
        if not parts:
            continue
        pci_id, dev_class, vendor_str, device_str = parts[0]
        if not PCI_RE.match(pci_id):
            continue
        clean_dev = re.sub(r"\s*\[[0-9a-fA-F]{4}:[0-9a-fA-F]{4}\]\s*$", "", device_str).strip()
        clean_ven = re.sub(r"\s*\[[0-9a-fA-F]{4}\]\s*$", "", vendor_str).strip()
        info[pci_id] = {
            "class_name": dev_class,
            "vendor_name": clean_ven,
            "model_name": clean_dev,
        }
    return info


def read_gpu_power(pci_id: str, vendor_id: str, driver: str, has_nvidia_smi: bool) -> dict[str, Any]:
    if not PCI_RE.match(pci_id):
        return {"runtime_status": "unknown", "power_state": "unknown", "control": "unknown"}
    dev_dir = Path(f"/sys/bus/pci/devices/{pci_id}")
    rt_status = read_text(dev_dir / "power" / "runtime_status") or "unknown"
    pwr_state = read_text(dev_dir / "power_state") or "unknown"
    ctrl = read_text(dev_dir / "power" / "control") or "unknown"

    # Distinguish D3hot vs D3cold when suspended
    if rt_status == "suspended" and pwr_state in ("D3hot", "D3cold"):
        effective_power = pwr_state
    elif rt_status == "suspended":
        effective_power = "suspended"
    elif rt_status == "active":
        effective_power = f"active ({pwr_state})" if pwr_state != "unknown" else "active"
    else:
        effective_power = pwr_state if pwr_state != "unknown" else rt_status

    utilization: int | None = None
    power_watts: float | None = None
    temp_c: int | None = None
    awake_reason = ""

    # AMD sysfs utilization (does not wake anything)
    busy_raw = read_text(dev_dir / "gpu_busy_percent")
    if busy_raw.isdigit():
        utilization = int(busy_raw)

    # NVIDIA: ONLY query nvidia-smi when runtime_status == "active" so a suspended dGPU stays asleep!
    if vendor_id == "0x10de" and driver == "nvidia" and has_nvidia_smi:
        if rt_status == "active":
            rc, out, _ = run_cmd(
                [
                    "nvidia-smi",
                    f"--id={pci_id}",
                    "--query-gpu=utilization.gpu,power.draw,temperature.gpu",
                    "--format=csv,noheader,nounits",
                ],
                timeout=2.5,
            )
            if rc == 0 and out.strip():
                cols = [c.strip() for c in out.strip().splitlines()[0].split(",")]
                if len(cols) >= 1 and cols[0].isdigit():
                    utilization = int(cols[0])
                if len(cols) >= 2:
                    try:
                        power_watts = round(float(cols[1]), 2)
                    except ValueError:
                        pass
                if len(cols) >= 3:
                    try:
                        temp_c = int(round(float(cols[2])))
                    except ValueError:
                        pass
            # Check processes keeping NVIDIA active if any
            rc_p, out_p, _ = run_cmd(
                [
                    "nvidia-smi",
                    f"--id={pci_id}",
                    "--query-compute-apps=process_name",
                    "--format=csv,noheader",
                ],
                timeout=2.0,
            )
            if rc_p == 0 and out_p.strip():
                procs = [p.strip() for p in out_p.splitlines() if p.strip()]
                if procs:
                    awake_reason = "Active apps: " + ", ".join(procs[:3])
            if not awake_reason:
                awake_reason = "GPU in D0 (compositor/probe or graphics client holding device)"
        else:
            awake_reason = ""

    return {
        "runtime_status": rt_status,
        "power_state": pwr_state,
        "control": ctrl,
        "effective": effective_power,
        "utilization": utilization,
        "power_watts": power_watts,
        "temp_c": temp_c,
        "awake_reason": awake_reason,
    }


def probe_vaapi(render_node: str, vendor_id: str) -> dict[str, Any]:
    if not render_node or not RENDER_RE.match(render_node) or not shutil.which("vainfo"):
        return {"available": False, "driver": "", "libva_driver": "", "version": "", "profiles": []}

    # Hint driver name for clean probing without touching other GPUs
    env = os.environ.copy()
    if vendor_id == "0x8086":
        # Let vainfo auto-pick iHD/i965 on Intel render node
        env.pop("LIBVA_DRIVER_NAME", None)
    elif vendor_id in ("0x1002", "0x1022"):
        env["LIBVA_DRIVER_NAME"] = "radeonsi"

    rc, out, err = run_cmd(["vainfo", "--display", "drm", "--device", render_node], timeout=4.0, env=env)
    text = out + "\n" + err
    vld = "VAEntrypointVLD" in text
    drv_m = re.search(r"Driver version:\s*([^\r\n]+)", text, re.IGNORECASE)
    ver_m = re.search(r"VA-API version:\s*([^\s\r\n]+)", text, re.IGNORECASE)
    drv = drv_m.group(1).strip() if drv_m else ""
    ver = ver_m.group(1).strip() if ver_m else ""

    libva_drv = ""
    if re.search(r"\biHD\b", drv, re.IGNORECASE):
        libva_drv = "iHD"
    elif re.search(r"\bi965\b", drv, re.IGNORECASE):
        libva_drv = "i965"
    elif re.search(r"radeonsi|mesa gallium", drv, re.IGNORECASE) and vendor_id in ("0x1002", "0x1022"):
        libva_drv = "radeonsi"

    profiles = re.findall(r"(VAProfile\w+)\s*:\s*VAEntrypointVLD", text)
    return {
        "available": rc == 0 and vld,
        "driver": drv,
        "libva_driver": libva_drv,
        "version": ver,
        "profiles": profiles[:12],
    }


def probe_vulkan(gpus: list[dict[str, Any]]) -> dict[str, Any]:
    result: dict[str, Any] = {
        "available": False,
        "devices": [],
        "mpv_devices": [],
        "icd_files": {},
    }

    icd_dir = Path("/usr/share/vulkan/icd.d")
    if icd_dir.is_dir():
        for f in sorted(icd_dir.glob("*.json")):
            name = f.name.lower()
            if "intel" in name and "hasvk" not in name:
                result["icd_files"]["intel"] = str(f)
            elif "nvidia" in name:
                result["icd_files"]["nvidia"] = str(f)
            elif "radeon" in name or "amd" in name:
                result["icd_files"]["amd"] = str(f)

    if shutil.which("mpv"):
        rc, out, _ = run_cmd(["mpv", "--vulkan-device=help"], timeout=4.0)
        if rc == 0:
            for line in out.splitlines():
                m = re.match(r"^\s*'([^']+)'\s+\(GPU\s+(\d+),\s+PCI ID\s+([0-9a-fA-F]{4}):([0-9a-fA-F]{4}),\s+UUID\s+([^,]+),\s+Driver\s+([^)]+)\)", line)
                if m:
                    result["mpv_devices"].append({
                        "name": m.group(1),
                        "index": int(m.group(2)),
                        "vendor_id": "0x" + m.group(3).lower(),
                        "device_id": "0x" + m.group(4).lower(),
                        "uuid": m.group(5).strip(),
                        "driver": m.group(6).strip(),
                    })

    if shutil.which("vulkaninfo"):
        rc, out, _ = run_cmd(["vulkaninfo", "--summary"], timeout=5.0)
        if rc == 0:
            result["available"] = True
            cur: dict[str, Any] = {}
            for line in out.splitlines():
                s = line.strip()
                if re.match(r"^GPU\d+:$", s):
                    if cur:
                        result["devices"].append(cur)
                    cur = {"gpu_index": s[:-1]}
                elif "=" in s and cur:
                    k, v = [p.strip() for p in s.split("=", 1)]
                    cur[k] = v
            if cur:
                result["devices"].append(cur)

    # Match Vulkan devices back to PCI GPUs by vendor_id + device_id
    for gpu in gpus:
        v_hex = gpu["vendor_id"].lower()
        d_hex = gpu["device_device_id"].lower()
        for vd in result["mpv_devices"]:
            if vd["vendor_id"] == v_hex and vd["device_id"] == d_hex:
                gpu["vulkan_available"] = True
                gpu["vulkan_device_name"] = vd["name"]
                gpu["vulkan_device_uuid"] = vd["uuid"]
                gpu["vulkan_driver"] = vd["driver"]
                break
        if not gpu["vulkan_available"]:
            for vd in result["devices"]:
                if vd.get("vendorID", "").lower() == v_hex and vd.get("deviceID", "").lower() == d_hex:
                    gpu["vulkan_available"] = True
                    gpu["vulkan_device_name"] = vd.get("deviceName", "")
                    gpu["vulkan_device_uuid"] = vd.get("deviceUUID", "")
                    gpu["vulkan_driver"] = vd.get("driverName", "")
                    break

    return result


def probe_mpv_capabilities() -> dict[str, Any]:
    caps = {
        "mpvpaper": bool(shutil.which("mpvpaper")),
        "mpv": bool(shutil.which("mpv")),
        "gpu_contexts": [],
        "hwdecs": [],
        "egl_vendors": {},
    }

    egl_dir = Path("/usr/share/glvnd/egl_vendor.d")
    if egl_dir.is_dir():
        for f in sorted(egl_dir.glob("*.json")):
            n = f.name.lower()
            if "mesa" in n:
                caps["egl_vendors"]["mesa"] = str(f)
            elif "nvidia" in n:
                caps["egl_vendors"]["nvidia"] = str(f)

    if caps["mpv"]:
        rc, out, _ = run_cmd(["mpv", "--gpu-context=help"], timeout=3.0)
        if rc == 0:
            for line in out.splitlines():
                m = re.match(r"^\s{2}([a-zA-Z0-9_-]+)\s{2,}", line)
                if m:
                    caps["gpu_contexts"].append(m.group(1))
        rc_h, out_h, _ = run_cmd(["mpv", "--hwdec=help"], timeout=3.0)
        if rc_h == 0:
            seen = set()
            for line in out_h.splitlines():
                m = re.match(r"^\s{2}([a-zA-Z0-9_-]+)(?:\s|$)", line)
                if m:
                    val = m.group(1)
                    if val not in seen:
                        seen.add(val)
                        caps["hwdecs"].append(val)

    return caps


def probe_glxinfo() -> str:
    if not shutil.which("glxinfo"):
        return ""
    rc, out, _ = run_cmd(["glxinfo", "-B"], timeout=3.0)
    if rc != 0:
        return ""
    m = re.search(r"OpenGL renderer string:\s*([^\r\n]+)", out)
    return m.group(1).strip() if m else ""


def collect_gpus(include_capabilities: bool = True) -> dict[str, Any]:
    lspci_map = parse_lspci_names()
    has_nvidia_smi = bool(shutil.which("nvidia-smi"))
    drm_dir = Path("/sys/class/drm")

    by_pci: dict[str, dict[str, Any]] = {}
    if drm_dir.is_dir():
        for entry in sorted(drm_dir.iterdir()):
            name = entry.name
            if not (re.match(r"^card\d+$", name) or re.match(r"^renderD\d+$", name)):
                continue
            dev_link = entry / "device"
            if not dev_link.exists():
                continue
            real_dev = dev_link.resolve()
            pci_id = real_dev.name
            if not PCI_RE.match(pci_id):
                continue

            if pci_id not in by_pci:
                vendor_id = read_text(real_dev / "vendor").lower()
                device_id = read_text(real_dev / "device").lower()
                boot_vga = read_text(real_dev / "boot_vga") == "1"
                drv_path = real_dev / "driver"
                driver = drv_path.resolve().name if drv_path.exists() else ""
                linfo = lspci_map.get(pci_id, {})
                vendor_short = VENDOR_NAMES.get(vendor_id, linfo.get("vendor_name", "Unknown"))
                model = linfo.get("model_name") or f"{vendor_short} GPU ({device_id})"
                is_discrete = vendor_id == "0x10de" or (not boot_vga and vendor_id in ("0x1002", "0x10de"))
                gpu_role = "dedicated" if is_discrete and not boot_vga else "integrated"
                if vendor_id == "0x8086":
                    gpu_role = "integrated"
                elif vendor_id == "0x10de":
                    gpu_role = "dedicated"

                by_pci[pci_id] = {
                    "pci_id": pci_id,
                    "vendor_id": vendor_id,
                    "device_device_id": device_id,
                    "vendor": vendor_short,
                    "name": model,
                    "driver": driver,
                    "boot_vga": boot_vga,
                    "role": gpu_role,
                    "card_node": "",
                    "render_node": "",
                    "available": True,
                    "vulkan_available": False,
                    "vulkan_device_name": "",
                    "vulkan_device_uuid": "",
                    "vulkan_driver": "",
                    "vaapi": {"available": False, "driver": "", "libva_driver": "", "version": "", "profiles": []},
                    "nvdec_available": vendor_id == "0x10de" and driver == "nvidia",
                    "opengl_available": True,
                    "power": read_gpu_power(pci_id, vendor_id, driver, has_nvidia_smi),
                }

            if name.startswith("card") and not by_pci[pci_id]["card_node"]:
                by_pci[pci_id]["card_node"] = f"/dev/dri/{name}"
            elif name.startswith("renderD") and not by_pci[pci_id]["render_node"]:
                by_pci[pci_id]["render_node"] = f"/dev/dri/{name}"

    gpus = list(by_pci.values())
    # Sort integrated first, then by render node / PCI ID
    gpus.sort(key=lambda g: (0 if g["role"] == "integrated" else 1, g["render_node"] or "z", g["pci_id"]))

    if not include_capabilities:
        return {
            "timestamp": int(time.time()),
            "gpus": gpus,
        }

    mpv_caps = probe_mpv_capabilities()
    vk_caps = probe_vulkan(gpus)
    gl_renderer = probe_glxinfo()

    for gpu in gpus:
        # VAAPI probe only on non-NVIDIA or when render_node exists; on NVIDIA without nouveau/vdpau-va, vainfo usually fails
        if gpu["render_node"] and gpu["vendor_id"] != "0x10de":
            gpu["vaapi"] = probe_vaapi(gpu["render_node"], gpu["vendor_id"])

    return {
        "timestamp": int(time.time()),
        "hybrid": len(gpus) > 1,
        "gpus": gpus,
        "mpv": mpv_caps,
        "vulkan": {
            "available": vk_caps["available"],
            "icd_files": vk_caps["icd_files"],
        },
        "default_gl_renderer": gl_renderer,
        "tools": {
            "lspci": bool(shutil.which("lspci")),
            "vulkaninfo": bool(shutil.which("vulkaninfo")),
            "vainfo": bool(shutil.which("vainfo")),
            "glxinfo": bool(shutil.which("glxinfo")),
            "nvidia_smi": has_nvidia_smi,
            "mpvpaper": mpv_caps["mpvpaper"],
            "mpv": mpv_caps["mpv"],
        },
    }


def run_config_test(video_path: str, mpv_args_json: str, env_json: str) -> dict[str, Any]:
    """
    Runs a real short mpv verification pass (using --vo=gpu or --vo=gpu-next with
    --frames=12 --ao=null) to capture the actual GL_RENDERER / Vulkan device and
    active hwdec without guessing from env vars.
    """
    if not shutil.which("mpv"):
        return {"ok": False, "error": "mpv is not installed"}
    if not video_path or not os.path.isfile(video_path):
        return {"ok": False, "error": "No valid video wallpaper file selected to test"}

    try:
        extra_args = json.loads(mpv_args_json) if mpv_args_json else []
        extra_env = json.loads(env_json) if env_json else {}
    except json.JSONDecodeError as exc:
        return {"ok": False, "error": f"Invalid test arguments: {exc}"}

    env = os.environ.copy()
    for k, v in extra_env.items():
        if isinstance(k, str) and isinstance(v, str):
            env[k] = v

    # Strip wallpaper-specific infinite loop / ipc options and run a short 25-frame probe
    filtered = [
        a for a in extra_args
        if isinstance(a, str)
        and not a.startswith("loop=")
        and not a.startswith("input-ipc-server=")
        and not a.startswith("pause=")
        and not a.startswith("start=")
    ]
    cmd = ["mpv", "--no-config", "--no-audio", "--frames=25", "--msg-level=vo=v,hwdec=v,cplayer=info"]
    for opt in filtered:
        cmd.append(f"--{opt}" if not opt.startswith("-") else opt)
    cmd.append(video_path)

    rc, out, err = run_cmd(cmd, timeout=10.0, env=env)
    log = out + "\n" + err

    actual_renderer = ""
    actual_vulkan = ""
    actual_hwdec = "no"
    actual_api = ""

    m_gl = re.search(r"GL_RENDERER='([^']+)'", log)
    if m_gl:
        actual_renderer = m_gl.group(1)
    m_vk = re.search(r"Using Vulkan device:\s*([^\r\n]+)", log)
    if not m_vk:
        m_vk = re.search(r"Initialized Vulkan device\s*'([^']+)'", log, re.IGNORECASE)
    if m_vk:
        actual_vulkan = m_vk.group(1).strip()
    m_hw = re.search(r"Using hardware decoding \(([^)]+)\)", log)
    if m_hw:
        actual_hwdec = m_hw.group(1).strip()
    m_api = re.search(r"\[vo/gpu(?:-next)?/([^\]]+)\]", log)
    if m_api:
        actual_api = m_api.group(1).strip()

    return {
        "ok": rc == 0,
        "exit_code": rc,
        "actual_renderer": actual_renderer,
        "actual_vulkan_device": actual_vulkan,
        "actual_hwdec": actual_hwdec,
        "actual_api": actual_api,
        "error": "" if rc == 0 else (err.strip().splitlines()[-1] if err.strip() else f"mpv exited with code {rc}"),
    }


def inspect_live_processes() -> dict[str, Any]:
    """
    Inspects running mpvpaper processes from /proc/<pid>/{cmdline,environ,fd,maps}
    and reads NVIDIA PCI runtime power state without waking a suspended dGPU.
    """
    procs: list[dict[str, Any]] = []
    proc_root = Path("/proc")
    if proc_root.is_dir():
        for entry in proc_root.iterdir():
            if not entry.name.isdigit():
                continue
            comm = read_text(entry / "comm")
            if comm != "mpvpaper":
                continue
            pid = int(entry.name)
            try:
                cmd_raw = (entry / "cmdline").read_bytes()
                cmdline = [x.decode("utf-8", errors="replace") for x in cmd_raw.split(b"\x00") if x]
            except OSError:
                cmdline = []

            env_map: dict[str, str] = {}
            try:
                env_raw = (entry / "environ").read_bytes()
                for item in env_raw.split(b"\x00"):
                    if b"=" in item:
                        k, v = item.split(b"=", 1)
                        ks = k.decode("utf-8", errors="replace")
                        if ks in ("DRI_PRIME", "LIBVA_DRIVER_NAME", "__EGL_VENDOR_LIBRARY_FILENAMES", "VK_ICD_FILENAMES", "__NV_PRIME_RENDER_OFFLOAD", "__GLX_VENDOR_LIBRARY_NAME", "LIBGL_ALWAYS_SOFTWARE"):
                            env_map[ks] = v.decode("utf-8", errors="replace")
            except OSError:
                pass

            dri_fds: list[str] = []
            nvidia_fds: list[str] = []
            fd_dir = entry / "fd"
            if fd_dir.is_dir():
                for f in fd_dir.iterdir():
                    try:
                        target = os.readlink(f)
                    except OSError:
                        continue
                    if target.startswith("/dev/dri/") and target not in dri_fds:
                        dri_fds.append(target)
                    elif target.startswith("/dev/nvidia") and target not in nvidia_fds:
                        nvidia_fds.append(target)

            intel_libs: list[str] = []
            nvidia_libs: list[str] = []
            try:
                maps_txt = (entry / "maps").read_text(encoding="utf-8", errors="replace")
                seen_libs = set()
                for line in maps_txt.splitlines():
                    parts = line.split()
                    if len(parts) < 6:
                        continue
                    p = parts[-1]
                    if p in seen_libs or not p.startswith("/"):
                        continue
                    seen_libs.add(p)
                    low = p.lower()
                    if "nvidia" in low or "libcuda" in low:
                        nvidia_libs.append(p)
                    elif any(tok in low for tok in ("ihd_drv_video", "i965_drv_video", "libegl_mesa", "iris_dri", "radeonsi")):
                        intel_libs.append(p)
            except OSError:
                pass

            procs.append({
                "pid": pid,
                "cmdline": cmdline,
                "env": env_map,
                "dri_fds": sorted(dri_fds),
                "nvidia_fds": sorted(nvidia_fds),
                "intel_libs": sorted(intel_libs),
                "nvidia_libs": sorted(nvidia_libs),
            })

    return {
        "timestamp": int(time.time()),
        "processes": procs,
    }


def main() -> int:
    args = sys.argv[1:]
    if "--power" in args:
        print(json.dumps(collect_gpus(include_capabilities=False)))
        return 0
    if "--inspect-live" in args:
        print(json.dumps(inspect_live_processes()))
        return 0
    if "--test" in args:
        idx = args.index("--test")
        video_path = args[idx + 1] if len(args) > idx + 1 else ""
        mpv_args_json = args[idx + 2] if len(args) > idx + 2 else "[]"
        env_json = args[idx + 3] if len(args) > idx + 3 else "{}"
        print(json.dumps(run_config_test(video_path, mpv_args_json, env_json)))
        return 0
    print(json.dumps(collect_gpus(include_capabilities=True)))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
