.pragma library

// Pure JS capability resolution, validation, and mpvpaper launch-spec builder
// for the ZenkaiPop Live Wallpaper GPU & Rendering Manager.

const PCI_ID_RE = /^[0-9a-fA-F]{4}:[0-9a-fA-F]{2}:[0-9a-fA-F]{2}\.[0-7]$/
const DRM_DEV_RE = /^\/dev\/dri\/(?:renderD\d+|card\d+)$/

function isValidPciId(v) {
    return typeof v === "string" && PCI_ID_RE.test(v.trim())
}

function isValidDrmPath(v) {
    return typeof v === "string" && DRM_DEV_RE.test(v.trim())
}

function normalizeProfile(p) {
    if (p === "battery-saver" || p === "balanced" || p === "performance" || p === "custom")
        return p
    return "battery-saver"
}

function normalizeGpuMode(m) {
    if (m === "auto" || m === "integrated" || m === "dedicated" || m === "custom")
        return m
    return "integrated"
}

function normalizeRenderBackend(b) {
    if (b === "auto" || b === "vulkan" || b === "opengl" || b === "software")
        return b
    return "opengl"
}

function normalizeDecoderBackend(d) {
    if (d === "auto" || d === "vaapi" || d === "nvdec" || d === "vulkan" || d === "software")
        return d
    return "auto"
}

function defaultConfig() {
    return {
        profile: "battery-saver",
        gpu: {
            mode: "integrated",
            pci_id: ""
        },
        rendering: {
            backend: "opengl"
        },
        decoding: {
            backend: "auto",
            device: ""
        },
        performance: {
            target_fps: 60,
            hardware_decoding: true
        }
    }
}

function normalizeConfig(raw) {
    const def = defaultConfig()
    if (!raw || typeof raw !== "object")
        return def

    const profile = normalizeProfile(raw.profile)
    const g = raw.gpu && typeof raw.gpu === "object" ? raw.gpu : {}
    const r = raw.rendering && typeof raw.rendering === "object" ? raw.rendering : {}
    const d = raw.decoding && typeof raw.decoding === "object" ? raw.decoding : {}
    const perf = raw.performance && typeof raw.performance === "object" ? raw.performance : {}

    const fps = Number(perf.target_fps)
    const cleanFps = isFinite(fps) && fps >= 0 && fps <= 240 ? Math.round(fps) : def.performance.target_fps

    return {
        profile: profile,
        gpu: {
            mode: normalizeGpuMode(g.mode),
            pci_id: isValidPciId(g.pci_id) ? g.pci_id.trim().toLowerCase() : ""
        },
        rendering: {
            backend: normalizeRenderBackend(r.backend)
        },
        decoding: {
            backend: normalizeDecoderBackend(d.backend),
            device: isValidDrmPath(d.device) ? d.device.trim() : ""
        },
        performance: {
            target_fps: cleanFps,
            hardware_decoding: perf.hardware_decoding !== undefined ? !!perf.hardware_decoding : true
        }
    }
}

function applyProfile(currentCfg, profileId, probe) {
    const p = normalizeProfile(profileId)
    const base = normalizeConfig(currentCfg)
    if (p === "custom") {
        base.profile = "custom"
        return base
    }
    if (p === "battery-saver") {
        return {
            profile: "battery-saver",
            gpu: { mode: "integrated", pci_id: "" },
            rendering: { backend: "opengl" },
            decoding: { backend: "auto", device: "" },
            performance: { target_fps: 30, hardware_decoding: true }
        }
    }
    if (p === "balanced") {
        return {
            profile: "balanced",
            gpu: { mode: "integrated", pci_id: "" },
            rendering: { backend: "auto" },
            decoding: { backend: "auto", device: "" },
            performance: { target_fps: 60, hardware_decoding: true }
        }
    }
    // performance
    const hasDedicated = probe && Array.isArray(probe.gpus) && probe.gpus.some(g => g.role === "dedicated")
    return {
        profile: "performance",
        gpu: { mode: hasDedicated ? "dedicated" : "auto", pci_id: "" },
        rendering: { backend: "vulkan" },
        decoding: { backend: "auto", device: "" },
        performance: { target_fps: 0, hardware_decoding: true }
    }
}

function selectGpu(cfg, probe) {
    const gpus = probe && Array.isArray(probe.gpus) ? probe.gpus : []
    if (gpus.length === 0)
        return null

    const mode = normalizeGpuMode(cfg && cfg.gpu ? cfg.gpu.mode : "auto")
    const wantPci = cfg && cfg.gpu && isValidPciId(cfg.gpu.pci_id) ? cfg.gpu.pci_id.trim().toLowerCase() : ""

    if (mode === "custom" && wantPci) {
        const match = gpus.find(g => String(g.pci_id || "").toLowerCase() === wantPci)
        if (match)
            return match
    }
    if (mode === "integrated") {
        const igpu = gpus.find(g => g.role === "integrated") || gpus.find(g => g.boot_vga)
        if (igpu)
            return igpu
    }
    if (mode === "dedicated") {
        const dgpu = gpus.find(g => g.role === "dedicated")
        if (dgpu)
            return dgpu
    }
    // Auto: prefer integrated GPU on hybrid laptops to avoid waking dGPU
    return gpus.find(g => g.role === "integrated") || gpus.find(g => g.boot_vga) || gpus[0]
}

function supportedRenderBackends(gpu, probe) {
    const mpv = (probe && probe.mpv) || {}
    const ctxs = Array.isArray(mpv.gpu_contexts) ? mpv.gpu_contexts : []
    const hasWaylandVk = ctxs.length === 0 || ctxs.indexOf("waylandvk") !== -1
    const hasWaylandGl = ctxs.length === 0 || ctxs.indexOf("wayland") !== -1

    const out = ["auto"]
    if (gpu && gpu.vulkan_available && hasWaylandVk)
        out.push("vulkan")
    if ((!gpu || gpu.opengl_available !== false) && hasWaylandGl)
        out.push("opengl")
    out.push("software")
    return out
}

function supportedDecoders(gpu, renderBackend, probe) {
    const mpv = (probe && probe.mpv) || {}
    const hwdecs = Array.isArray(mpv.hwdecs) ? mpv.hwdecs : []
    const hasMpvHw = name => hwdecs.length === 0 || hwdecs.indexOf(name) !== -1

    const out = ["auto"]
    if (gpu && gpu.vaapi && gpu.vaapi.available && hasMpvHw("vaapi"))
        out.push("vaapi")
    if (gpu && gpu.nvdec_available && hasMpvHw("nvdec"))
        out.push("nvdec")
    if (gpu && gpu.vulkan_available && (renderBackend === "vulkan" || renderBackend === "auto") && hwdecs.indexOf("vulkan") !== -1)
        out.push("vulkan")
    out.push("software")
    return out
}

function driPrimeForPci(pciId) {
    if (!isValidPciId(pciId))
        return ""
    return "pci-" + pciId.trim().toLowerCase().replace(/[:.]/g, "_")
}

function resolveEngine(rawCfg, probe, runtimeFailed) {
    const cfg = normalizeConfig(rawCfg)
    const p = probe || {}
    const gpu = selectGpu(cfg, p)
    const supportedRenders = supportedRenderBackends(gpu, p)

    let render = cfg.rendering.backend
    if (supportedRenders.indexOf(render) === -1)
        render = supportedRenders.indexOf("opengl") !== -1 ? "opengl" : "auto"

    const supportedDecs = supportedDecoders(gpu, render, p)
    let decoder = cfg.performance.hardware_decoding ? cfg.decoding.backend : "software"
    if (supportedDecs.indexOf(decoder) === -1)
        decoder = "auto"

    let fallback = false
    let fallbackReason = ""
    if (runtimeFailed) {
        render = "opengl"
        decoder = "software"
        fallback = true
        fallbackReason = "Selected GPU/decoder backend failed at runtime — fell back to OpenGL + Software decode"
    } else if (render === "software") {
        decoder = "software"
    }

    const env = {}
    const mpvArgs = []

    const icds = (p.vulkan && p.vulkan.icd_files) || {}
    const eglVendors = (p.mpv && p.mpv.egl_vendors) || {}

    if (render === "software") {
        env.LIBGL_ALWAYS_SOFTWARE = "1"
        if (eglVendors.mesa)
            env.__EGL_VENDOR_LIBRARY_FILENAMES = eglVendors.mesa
        mpvArgs.push("vo=wlshm")
    } else {
        if (gpu) {
            const vendorId = String(gpu.vendor_id || "").toLowerCase()
            if (vendorId === "0x10de") {
                env.__NV_PRIME_RENDER_OFFLOAD = "1"
                env.__GLX_VENDOR_LIBRARY_NAME = "nvidia"
                if (eglVendors.nvidia)
                    env.__EGL_VENDOR_LIBRARY_FILENAMES = eglVendors.nvidia
                if (icds.nvidia && render === "vulkan")
                    env.VK_ICD_FILENAMES = icds.nvidia
            } else {
                const prime = !gpu.boot_vga ? driPrimeForPci(gpu.pci_id) : ""
                if (prime)
                    env.DRI_PRIME = prime
                if (eglVendors.mesa)
                    env.__EGL_VENDOR_LIBRARY_FILENAMES = eglVendors.mesa
                if (vendorId === "0x8086" && icds.intel && (render === "vulkan" || render === "auto"))
                    env.VK_ICD_FILENAMES = icds.intel
                else if ((vendorId === "0x1002" || vendorId === "0x1022") && icds.amd && (render === "vulkan" || render === "auto"))
                    env.VK_ICD_FILENAMES = icds.amd
            }
        }

        if (render === "vulkan") {
            mpvArgs.push("gpu-api=vulkan")
            mpvArgs.push("gpu-context=waylandvk")
            if (gpu && gpu.vulkan_device_uuid)
                mpvArgs.push("vulkan-device=" + gpu.vulkan_device_uuid)
            else if (gpu && gpu.vulkan_device_name)
                mpvArgs.push("vulkan-device=\"" + gpu.vulkan_device_name + "\"")
        } else if (render === "opengl") {
            mpvArgs.push("gpu-api=opengl")
            mpvArgs.push("gpu-context=wayland")
        }
    }

    // Hardware decoding configuration (independent from rendering backend).
    // IMPORTANT: Always set gpu-hwdec-interop explicitly! Leaving it at `auto`
    // causes libmpv to probe CUDA interop (dlopen libcuda.so + cuInit -> opens
    // /dev/nvidia* and wakes the dGPU) even when VA-API or software is selected.
    let effectiveDecoder = decoder
    let vaapiDevice = ""
    if (decoder === "software" || !cfg.performance.hardware_decoding) {
        mpvArgs.push("gpu-hwdec-interop=no")
        mpvArgs.push("hwdec=no")
        effectiveDecoder = "software"
    } else if (decoder === "vaapi" && gpu && gpu.vaapi && gpu.vaapi.available) {
        if (gpu.vaapi.libva_driver)
            env.LIBVA_DRIVER_NAME = gpu.vaapi.libva_driver
        vaapiDevice = isValidDrmPath(cfg.decoding.device) ? cfg.decoding.device : gpu.render_node
        mpvArgs.push("gpu-hwdec-interop=vaapi")
        mpvArgs.push("hwdec=vaapi,vaapi-copy")
        if (vaapiDevice)
            mpvArgs.push("vaapi-device=" + vaapiDevice)
    } else if (decoder === "nvdec" && gpu && gpu.nvdec_available) {
        mpvArgs.push("gpu-hwdec-interop=cuda")
        mpvArgs.push("hwdec=nvdec,nvdec-copy")
    } else if (decoder === "vulkan" && supportedDecs.indexOf("vulkan") !== -1) {
        mpvArgs.push("gpu-hwdec-interop=vulkan")
        mpvArgs.push("hwdec=vulkan,vulkan-copy")
    } else {
        // Automatic decoder selection
        if (gpu && gpu.vaapi && gpu.vaapi.available) {
            if (gpu.vaapi.libva_driver)
                env.LIBVA_DRIVER_NAME = gpu.vaapi.libva_driver
            vaapiDevice = gpu.render_node
            mpvArgs.push("gpu-hwdec-interop=vaapi")
            mpvArgs.push("hwdec=vaapi,vaapi-copy")
            if (vaapiDevice)
                mpvArgs.push("vaapi-device=" + vaapiDevice)
            effectiveDecoder = "vaapi"
        } else if (gpu && gpu.nvdec_available) {
            mpvArgs.push("gpu-hwdec-interop=cuda")
            mpvArgs.push("hwdec=nvdec,nvdec-copy")
            effectiveDecoder = "nvdec"
        } else {
            mpvArgs.push("gpu-hwdec-interop=no")
            mpvArgs.push("hwdec=no")
            effectiveDecoder = "software"
        }
    }

    if (cfg.performance.target_fps > 0)
        mpvArgs.push("vf=fps=" + cfg.performance.target_fps)

    const envPairs = []
    const envKeys = Object.keys(env).sort()
    for (let i = 0; i < envKeys.length; i++) {
        const k = envKeys[i]
        envPairs.push(k + "=" + env[k])
    }

    return {
        config: cfg,
        gpu: gpu,
        gpuName: gpu ? gpu.name : "Default GPU",
        gpuVendor: gpu ? gpu.vendor : "Unknown",
        gpuPciId: gpu ? gpu.pci_id : "",
        renderNode: gpu ? gpu.render_node : "",
        renderBackend: render,
        decoderBackend: effectiveDecoder,
        vaapiDevice: vaapiDevice,
        supportedRenderBackends: supportedRenders,
        supportedDecoders: supportedDecs,
        env: env,
        envPairs: envPairs,
        mpvArgs: mpvArgs,
        fallback: fallback,
        message: fallbackReason || (
            (gpu ? (gpu.vendor + " " + gpu.role) : "Auto GPU")
            + " · " + render.toUpperCase()
            + " · " + effectiveDecoder.toUpperCase()
            + (cfg.performance.target_fps > 0 ? " @ " + cfg.performance.target_fps + " fps" : "")
        )
    }
}

function buildEngineMpvOptions(baseOptions, resolved) {
    const tokens = String(baseOptions || "").trim().split(/\s+/).filter(Boolean)
    const stripPrefixes = ["hwdec=", "gpu-hwdec-interop=", "vaapi-device=", "gpu-api=", "gpu-context=", "vulkan-device=", "vo=", "vf=fps="]
    const filtered = []
    for (let i = 0; i < tokens.length; i++) {
        const t = tokens[i]
        if (stripPrefixes.some(p => t.indexOf(p) === 0))
            continue
        filtered.push(t)
    }
    const extra = resolved && Array.isArray(resolved.mpvArgs) ? resolved.mpvArgs : []
    for (let i = 0; i < extra.length; i++)
        filtered.push(extra[i])
    return filtered.join(" ")
}
