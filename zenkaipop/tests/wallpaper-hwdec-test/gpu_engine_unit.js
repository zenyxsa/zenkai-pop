// node tests/wallpaper-hwdec-test/gpu_engine_unit.js
// Unit tests for modules/common/functions/GpuEngineMath.js
const assert = require("assert")
const fs = require("fs")
const locate = require("../lib/locate")

const src = fs.readFileSync(locate("modules/common/functions/GpuEngineMath.js"), "utf8").replace(".pragma library", "")
const G = new Function(src + "\nreturn { isValidPciId, isValidDrmPath, defaultConfig, normalizeConfig, applyProfile, selectGpu, supportedRenderBackends, supportedDecoders, resolveEngine, buildEngineMpvOptions }")()

const hybridProbe = {
    hybrid: true,
    gpus: [
        {
            pci_id: "0000:00:02.0",
            vendor_id: "0x8086",
            vendor: "Intel",
            name: "Raptor Lake-P [UHD Graphics]",
            driver: "i915",
            boot_vga: true,
            role: "integrated",
            card_node: "/dev/dri/card1",
            render_node: "/dev/dri/renderD128",
            vulkan_available: true,
            vulkan_device_name: "Intel(R) Graphics (RPL-P)",
            vulkan_device_uuid: "8680a8a7-0400-0000-0002-000000000000",
            vaapi: { available: true, driver: "Intel iHD driver", libva_driver: "iHD" },
            nvdec_available: false,
            opengl_available: true
        },
        {
            pci_id: "0000:01:00.0",
            vendor_id: "0x10de",
            vendor: "NVIDIA",
            name: "NVIDIA GeForce RTX 3050 6GB Laptop GPU",
            driver: "nvidia",
            boot_vga: false,
            role: "dedicated",
            card_node: "/dev/dri/card0",
            render_node: "/dev/dri/renderD129",
            vulkan_available: true,
            vulkan_device_name: "NVIDIA GeForce RTX 3050 6GB Laptop GPU",
            vulkan_device_uuid: "04bdc904-84ec-0d64-7658-b6207133ab60",
            vaapi: { available: false, driver: "", libva_driver: "" },
            nvdec_available: true,
            opengl_available: true
        }
    ],
    mpv: {
        mpvpaper: true,
        mpv: true,
        gpu_contexts: ["auto", "waylandvk", "wayland"],
        hwdecs: ["vulkan", "nvdec", "vaapi", "auto-safe"],
        egl_vendors: {
            mesa: "/usr/share/glvnd/egl_vendor.d/50_mesa.json",
            nvidia: "/usr/share/glvnd/egl_vendor.d/10_nvidia.json"
        }
    },
    vulkan: {
        available: true,
        icd_files: {
            intel: "/usr/share/vulkan/icd.d/intel_icd.json",
            nvidia: "/usr/share/vulkan/icd.d/nvidia_icd.json"
        }
    }
}

// 1. Validation
assert.strictEqual(G.isValidPciId("0000:00:02.0"), true)
assert.strictEqual(G.isValidPciId("0000:00:02.0; rm -rf /"), false)
assert.strictEqual(G.isValidDrmPath("/dev/dri/renderD128"), true)
assert.strictEqual(G.isValidDrmPath("/tmp/evil"), false)

// 2. Default config = Battery Saver on integrated GPU
const def = G.defaultConfig()
assert.strictEqual(def.profile, "battery-saver")
assert.strictEqual(def.gpu.mode, "integrated")

// 3. Invalid config falls back safely
const normBad = G.normalizeConfig({ profile: "bogus", gpu: { mode: "evil", pci_id: "bad" }, decoding: { device: "/etc/passwd" }, performance: { target_fps: 9999 } })
assert.strictEqual(normBad.profile, "battery-saver")
assert.strictEqual(normBad.gpu.mode, "integrated")
assert.strictEqual(normBad.gpu.pci_id, "")
assert.strictEqual(normBad.decoding.device, "")

// 4. Intel Battery Saver resolution (boot_vga=true -> no DRI_PRIME needed, explicit gpu-hwdec-interop=vaapi)
const intelRes = G.resolveEngine(def, hybridProbe, false)
assert.strictEqual(intelRes.gpuPciId, "0000:00:02.0")
assert.strictEqual(intelRes.renderBackend, "opengl")
assert.strictEqual(intelRes.decoderBackend, "vaapi")
assert.strictEqual(intelRes.env.DRI_PRIME, undefined)
assert.strictEqual(intelRes.env.LIBVA_DRIVER_NAME, "iHD")
assert.strictEqual(intelRes.env.__EGL_VENDOR_LIBRARY_FILENAMES, "/usr/share/glvnd/egl_vendor.d/50_mesa.json")
assert.ok(intelRes.mpvArgs.includes("gpu-hwdec-interop=vaapi"))
assert.ok(intelRes.mpvArgs.includes("hwdec=vaapi,vaapi-copy"))
assert.ok(intelRes.mpvArgs.includes("vaapi-device=/dev/dri/renderD128"))

// 5. Intel Vulkan + VAAPI (independent rendering & decoding)
const intelVk = G.resolveEngine({
    profile: "custom",
    gpu: { mode: "integrated", pci_id: "" },
    rendering: { backend: "vulkan" },
    decoding: { backend: "vaapi", device: "/dev/dri/renderD128" },
    performance: { target_fps: 60, hardware_decoding: true }
}, hybridProbe, false)
assert.strictEqual(intelVk.renderBackend, "vulkan")
assert.strictEqual(intelVk.decoderBackend, "vaapi")
assert.strictEqual(intelVk.env.VK_ICD_FILENAMES, "/usr/share/vulkan/icd.d/intel_icd.json")
assert.ok(intelVk.mpvArgs.includes("gpu-context=waylandvk"))
assert.ok(intelVk.mpvArgs.includes("vulkan-device=8680a8a7-0400-0000-0002-000000000000"))

// 6. NVIDIA Performance profile
const nvPerf = G.resolveEngine(G.applyProfile(def, "performance", hybridProbe), hybridProbe, false)
assert.strictEqual(nvPerf.gpuPciId, "0000:01:00.0")
assert.strictEqual(nvPerf.renderBackend, "vulkan")
assert.strictEqual(nvPerf.decoderBackend, "nvdec")
assert.strictEqual(nvPerf.env.__NV_PRIME_RENDER_OFFLOAD, "1")
assert.strictEqual(nvPerf.env.VK_ICD_FILENAMES, "/usr/share/vulkan/icd.d/nvidia_icd.json")

// 7. Decoder filtering: Intel does NOT expose nvdec; NVIDIA does NOT expose vaapi
const intelDecs = G.supportedDecoders(hybridProbe.gpus[0], "opengl", hybridProbe)
assert.ok(intelDecs.includes("vaapi"))
assert.ok(!intelDecs.includes("nvdec"))
assert.ok(!intelDecs.includes("vulkan")) // vulkan decoder not exposed under opengl

const nvDecs = G.supportedDecoders(hybridProbe.gpus[1], "opengl", hybridProbe)
assert.ok(nvDecs.includes("nvdec"))
assert.ok(!nvDecs.includes("vaapi"))

// 8. Runtime fallback
const fb = G.resolveEngine(def, hybridProbe, true)
assert.strictEqual(fb.fallback, true)
assert.strictEqual(fb.renderBackend, "opengl")
assert.strictEqual(fb.decoderBackend, "software")
assert.ok(fb.mpvArgs.includes("hwdec=no"))

console.log("gpu_engine_unit: all checks passed")
