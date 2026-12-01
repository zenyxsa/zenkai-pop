use std::collections::VecDeque;
use std::env;
use std::f64::consts::PI;
use std::fs::File;
use std::io::{self, BufReader, BufWriter, Read, Write};
use std::process::{Child, Command, Stdio};
use std::thread;
use std::time::{Duration, Instant};

const SR: f64 = 44100.0;
const SR_U32: u32 = 44100;
const HOP: usize = 735; // 60 frames/sec
const NBANDS: usize = 24;
const BAND_LO: f64 = 40.0;
const BAND_HI: f64 = 14000.0;

const LEAD_LO: f64 = 150.0;
const LEAD_HI: f64 = 1100.0;
const BASS_LO: f64 = 44.0;
const BASS_HI: f64 = 200.0;
const LEAD_CLARITY: f64 = 0.82;

// Onset roles, as bins of the 1024-point spectrum (43 Hz each)
const B_LOW: (usize, usize) = (1, 4);
const B_BODY: (usize, usize) = (4, 15);
const B_NOISE: (usize, usize) = (47, 210);
const B_HAT: (usize, usize) = (163, 373);

#[inline]
fn clamp(x: f64, lo: f64, hi: f64) -> f64 {
    if x < lo {
        lo
    } else if x > hi {
        hi
    } else {
        x
    }
}

#[inline]
fn round_dp(x: f64, dp: i32) -> f64 {
    let m = 10f64.powi(dp);
    let r = (x * m).round() / m;
    if r == 0.0 { 0.0 } else { r }
}

// ---------------------------------------------------------------------------
// Zero-dependency iterative radix-2 Cooley-Tukey FFT / IFFT (f64)
// ---------------------------------------------------------------------------
struct FftPlan {
    n: usize,
    bitrev: Vec<usize>,
    twiddle_fwd: Vec<(f64, f64)>, // len n/2
    twiddle_inv: Vec<(f64, f64)>, // len n/2
}

impl FftPlan {
    fn new(n: usize) -> Self {
        assert!(n.is_power_of_two());
        let bits = n.trailing_zeros();
        let mut bitrev = vec![0usize; n];
        for i in 0..n {
            bitrev[i] = i.reverse_bits() >> (usize::BITS - bits);
        }
        let half = n / 2;
        let mut twiddle_fwd = Vec::with_capacity(half);
        let mut twiddle_inv = Vec::with_capacity(half);
        for k in 0..half {
            let ang = 2.0 * PI * (k as f64) / (n as f64);
            let (s, c) = ang.sin_cos();
            twiddle_fwd.push((c, -s));
            twiddle_inv.push((c, s));
        }
        Self { n, bitrev, twiddle_fwd, twiddle_inv }
    }

    fn fft_inplace(&self, re: &mut [f64], im: &mut [f64], inverse: bool) {
        let n = self.n;
        for i in 0..n {
            let j = self.bitrev[i];
            if i < j {
                re.swap(i, j);
                im.swap(i, j);
            }
        }
        let tw = if inverse { &self.twiddle_inv } else { &self.twiddle_fwd };
        let mut len = 2;
        while len <= n {
            let half = len / 2;
            let step = n / len;
            for i in (0..n).step_by(len) {
                for j in 0..half {
                    let (wr, wi) = tw[j * step];
                    let ur = re[i + j];
                    let ui = im[i + j];
                    let vr = re[i + j + half] * wr - im[i + j + half] * wi;
                    let vi = re[i + j + half] * wi + im[i + j + half] * wr;
                    re[i + j] = ur + vr;
                    im[i + j] = ui + vi;
                    re[i + j + half] = ur - vr;
                    im[i + j + half] = ui - vi;
                }
            }
            len <<= 1;
        }
        if inverse {
            let inv_n = 1.0 / (n as f64);
            for i in 0..n {
                re[i] *= inv_n;
                im[i] *= inv_n;
            }
        }
    }
}

struct RoleTracker {
    hist: VecDeque<f64>,
    floor: f64,
    k: f64,
    refractory: f64,
    prev: f64,
    peak: f64,
    last: f64,
}

impl RoleTracker {
    fn new(floor: f64, k: f64, refractory: f64) -> Self {
        Self {
            hist: VecDeque::with_capacity(64),
            floor,
            k,
            refractory,
            prev: 0.0,
            peak: 0.0,
            last: -1e9,
        }
    }

    fn update(&mut self, flux: f64, t: f64) -> f64 {
        let thr = if self.hist.len() >= 10 {
            let n = self.hist.len() as f64;
            let mean = self.hist.iter().sum::<f64>() / n;
            let var = self.hist.iter().map(|&v| (v - mean) * (v - mean)).sum::<f64>() / n;
            mean + self.k * var.sqrt() + self.floor
        } else {
            1e9
        };
        self.peak = (self.peak * 0.994).max(flux);
        let fire = flux > thr && flux >= self.prev * 0.98 && (t - self.last) >= self.refractory;
        self.prev = flux;
        if self.hist.len() == 60 {
            self.hist.pop_front();
        }
        self.hist.push_back(flux);
        if !fire {
            return 0.0;
        }
        self.last = t;
        clamp(flux / self.peak.max(1e-9), 0.05, 1.0)
    }
}

struct Analyzer {
    buf: [f32; 4096],
    hann1024: [f32; 1024],
    hann4096: [f32; 4096],
    band_idx: Vec<Vec<usize>>,
    tilt_db: [f64; NBANDS],
    ref_db: f64,
    peak: f64,
    prev_l: [f64; 513],
    tr_k: RoleTracker,
    tr_s: RoleTracker,
    tr_h: RoleTracker,
    flux_follow: f64,
    t: f64,
    tick: u64,
    last_v: Option<(f64, f64)>,
    last_kick: f64,
    last_snare: f64,
    lead_hist: VecDeque<f64>,
    lead_last: (f64, f64),
    bass_hz: f64,
    bass_cand: f64,
    bass_cand_n: u32,
    bass_gone: u32,
    bass_t: f64,

    // Reusable FFT plans & scratch buffers (zero heap allocs per frame!)
    fft1024: FftPlan,
    fft2048: FftPlan,
    fft4096: FftPlan,
    re1024: Vec<f64>,
    im1024: Vec<f64>,
    re2048: Vec<f64>,
    im2048: Vec<f64>,
    re4096: Vec<f64>,
    im4096: Vec<f64>,
    lead_freqs_ok: [bool; 1025],
    bass_freqs_ok: [bool; 1025],
}

impl Analyzer {
    fn new() -> Self {
        let mut hann1024 = [0.0f32; 1024];
        for i in 0..1024 {
            hann1024[i] = (0.5 * (1.0 - (2.0 * PI * (i as f64) / 1023.0).cos())) as f32;
        }
        let mut hann4096 = [0.0f32; 4096];
        for i in 0..4096 {
            hann4096[i] = (0.5 * (1.0 - (2.0 * PI * (i as f64) / 4095.0).cos())) as f32;
        }

        let mut edges = [0.0f64; NBANDS + 1];
        for i in 0..=NBANDS {
            edges[i] = BAND_LO * (BAND_HI / BAND_LO).powf((i as f64) / (NBANDS as f64));
        }

        let mut band_idx = Vec::with_capacity(NBANDS);
        let mut tilt_db = [0.0f64; NBANDS];
        for i in 0..NBANDS {
            let mut idx = Vec::new();
            for bin in 0..=2048 {
                let fr = (bin as f64) * SR / 4096.0;
                if fr >= edges[i] && fr < edges[i + 1] {
                    idx.push(bin);
                }
            }
            if idx.is_empty() {
                let mid = 0.5 * (edges[i] + edges[i + 1]);
                let mut best_bin = 0;
                let mut best_diff = f64::INFINITY;
                for bin in 0..=2048 {
                    let d = ((bin as f64) * SR / 4096.0 - mid).abs();
                    if d < best_diff {
                        best_diff = d;
                        best_bin = bin;
                    }
                }
                idx.push(best_bin);
            }
            band_idx.push(idx);
            let centre = (edges[i] * edges[i + 1]).sqrt();
            tilt_db[i] = 3.0 * (centre.max(100.0) / 100.0).log2();
        }

        let mut lead_freqs_ok = [false; 1025];
        let mut bass_freqs_ok = [false; 1025];
        for bin in 0..=1024 {
            let fr = (bin as f64) * SR / 2048.0;
            lead_freqs_ok[bin] = (130.0..=2500.0).contains(&fr);
            bass_freqs_ok[bin] = (35.0..=260.0).contains(&fr);
        }

        Self {
            buf: [0.0; 4096],
            hann1024,
            hann4096,
            band_idx,
            tilt_db,
            ref_db: -40.0,
            peak: 0.05,
            prev_l: [0.0; 513],
            tr_k: RoleTracker::new(0.02, 1.0, 0.12),
            tr_s: RoleTracker::new(0.05, 1.5, 0.12),
            tr_h: RoleTracker::new(0.04, 1.4, 0.06),
            flux_follow: 0.05,
            t: 0.0,
            tick: 0,
            last_v: None,
            last_kick: -1.0,
            last_snare: -1.0,
            lead_hist: VecDeque::with_capacity(4),
            lead_last: (0.0, -1.0),
            bass_hz: 0.0,
            bass_cand: 0.0,
            bass_cand_n: 0,
            bass_gone: 0,
            bass_t: -1.0,
            fft1024: FftPlan::new(1024),
            fft2048: FftPlan::new(2048),
            fft4096: FftPlan::new(4096),
            re1024: vec![0.0; 1024],
            im1024: vec![0.0; 1024],
            re2048: vec![0.0; 2048],
            im2048: vec![0.0; 2048],
            re4096: vec![0.0; 4096],
            im4096: vec![0.0; 4096],
            lead_freqs_ok,
            bass_freqs_ok,
        }
    }

    fn meters(&mut self) -> [i32; NBANDS] {
        for i in 0..4096 {
            self.re4096[i] = (self.buf[i] * self.hann4096[i]) as f64;
            self.im4096[i] = 0.0;
        }
        self.fft4096.fft_inplace(&mut self.re4096, &mut self.im4096, false);
        let scale = 1.0 / 1024.0;
        let mut db = [0.0f64; NBANDS];
        let mut top = f64::NEG_INFINITY;
        for i in 0..NBANDS {
            let mut mx = 0.0f64;
            for &bin in &self.band_idx[i] {
                let mag = (self.re4096[bin] * self.re4096[bin] + self.im4096[bin] * self.im4096[bin]).sqrt() * scale;
                if mag > mx {
                    mx = mag;
                }
            }
            let v = 20.0 * (mx + 1e-7).log10() + self.tilt_db[i];
            db[i] = v;
            if v > top {
                top = v;
            }
        }
        self.ref_db = top.max(self.ref_db - 0.05);
        let mut out = [0i32; NBANDS];
        for i in 0..NBANDS {
            let rel = clamp((db[i] - (self.ref_db - 48.0)) / 48.0, 0.0, 1.0);
            out[i] = (rel.powf(1.3) * 1000.0) as i32;
        }
        out
    }

    fn flux_bands(&mut self, scale_norm: f64) -> (f64, f64, f64, f64) {
        let start = 4096 - 1024;
        for i in 0..1024 {
            self.re1024[i] = (self.buf[start + i] as f64) * scale_norm * (self.hann1024[i] as f64);
            self.im1024[i] = 0.0;
        }
        self.fft1024.fft_inplace(&mut self.re1024, &mut self.im1024, false);
        let mut l = [0.0f64; 513];
        for bin in 0..513 {
            let spec = (self.re1024[bin] * self.re1024[bin] + self.im1024[bin] * self.im1024[bin]).sqrt() / 256.0;
            l[bin] = (300.0 * spec).ln_1p();
        }
        let mut rise = [0.0f64; 513];
        for bin in 0..513 {
            let mut r = self.prev_l[bin];
            if bin > 0 && self.prev_l[bin - 1] > r {
                r = self.prev_l[bin - 1];
            }
            if bin + 1 < 513 && self.prev_l[bin + 1] > r {
                r = self.prev_l[bin + 1];
            }
            rise[bin] = (l[bin] - r).max(0.0);
        }
        self.prev_l = l;

        let mean_band = |b: (usize, usize)| -> f64 {
            let s: f64 = rise[b.0..b.1].iter().sum();
            s / ((b.1 - b.0) as f64)
        };
        (mean_band(B_LOW), mean_band(B_BODY), mean_band(B_NOISE), mean_band(B_HAT))
    }

    // Band-limited 2048-sample signal + band energy + total rfft energy
    fn band_signal_2048(&mut self, scale_norm: f64, is_lead: bool) -> ([f64; 2048], f64, f64) {
        let start = 4096 - 2048;
        for i in 0..2048 {
            // Match python: lead casts frame to float32, bass keeps float64
            let v = if is_lead {
                (((self.buf[start + i] as f64) * scale_norm) as f32) as f64
            } else {
                (self.buf[start + i] as f64) * scale_norm
            };
            self.re2048[i] = v;
            self.im2048[i] = 0.0;
        }
        self.fft2048.fft_inplace(&mut self.re2048, &mut self.im2048, false);

        let mask = if is_lead { &self.lead_freqs_ok } else { &self.bass_freqs_ok };
        let mut total = 0.0f64;
        let mut kept = 0.0f64;
        for bin in 0..=1024 {
            let mag2 = self.re2048[bin] * self.re2048[bin] + self.im2048[bin] * self.im2048[bin];
            total += mag2;
            if mask[bin] {
                kept += mag2;
            } else {
                self.re2048[bin] = 0.0;
                self.im2048[bin] = 0.0;
            }
        }
        // Mirror Hermitian symmetry for full complex IFFT
        for bin in 1..1024 {
            self.re2048[2048 - bin] = self.re2048[bin];
            self.im2048[2048 - bin] = -self.im2048[bin];
        }
        self.fft2048.fft_inplace(&mut self.re2048, &mut self.im2048, true);
        let mut y = [0.0f64; 2048];
        y.copy_from_slice(&self.re2048[..2048]);
        (y, kept, total)
    }

    fn nsdf_pitch(&mut self, y: &[f64; 2048], fmin: f64, fmax: f64) -> (f64, f64) {
        let n = 2048usize;
        let lmin = (SR / fmax) as usize;
        let lmax = ((SR / fmin) as usize).min(n / 2);
        let e: f64 = y.iter().map(|&v| v * v).sum();
        if e < 1e-12 || lmax <= lmin + 2 {
            return (0.0, 0.0);
        }
        // Zero-padded 4096-point autocorrelation via FFT
        for i in 0..n {
            self.re4096[i] = y[i];
            self.im4096[i] = 0.0;
        }
        for i in n..4096 {
            self.re4096[i] = 0.0;
            self.im4096[i] = 0.0;
        }
        self.fft4096.fft_inplace(&mut self.re4096, &mut self.im4096, false);
        for i in 0..4096 {
            let p = self.re4096[i] * self.re4096[i] + self.im4096[i] * self.im4096[i];
            self.re4096[i] = p;
            self.im4096[i] = 0.0;
        }
        self.fft4096.fft_inplace(&mut self.re4096, &mut self.im4096, true);

        let mut sq = [0.0f64; 2049];
        for i in 0..n {
            sq[i + 1] = sq[i] + y[i] * y[i];
        }

        let mut nsdf = vec![0.0f64; lmax + 2];
        for tau in 0..=(lmax + 1) {
            let m = (sq[n - tau] + (sq[n] - sq[tau])).max(1e-12);
            nsdf[tau] = 2.0 * self.re4096[tau] / m;
        }

        let first_neg = (0..=lmax).find(|&i| nsdf[i] < 0.0);
        let start = match first_neg {
            Some(idx) => idx.max(lmin),
            None => return (0.0, 0.0),
        };
        if start >= lmax {
            return (0.0, 0.0);
        }

        let mut peaks = Vec::new();
        let mut best = f64::NEG_INFINITY;
        for i in start..lmax {
            let v = nsdf[i];
            if v > nsdf[i - 1] && v >= nsdf[i + 1] && v > 0.0 {
                peaks.push(i);
                if v > best {
                    best = v;
                }
            }
        }
        if peaks.is_empty() {
            return (0.0, 0.0);
        }
        let bi = *peaks.iter().find(|&&i| nsdf[i] >= 0.92 * best).unwrap();
        let a = nsdf[bi - 1];
        let b = nsdf[bi];
        let c = nsdf[(bi + 1).min(lmax)];
        let den = a - 2.0 * b + c;
        let off = if den < -1e-12 { 0.5 * (a - c) / den } else { 0.0 };
        let lag = (bi as f64) + clamp(off, -0.5, 0.5);
        (SR / lag, clamp(b, 0.0, 1.0))
    }

    fn process_and_write<W: Write>(&mut self, hop: &[f32; HOP], out: &mut W) -> io::Result<()> {
        self.buf.copy_within(HOP..4096, 0);
        self.buf[(4096 - HOP)..4096].copy_from_slice(hop);
        self.t += (HOP as f64) / SR;
        let t = self.t;

        let mut amp = 0.0f32;
        for &s in hop {
            let a = s.abs();
            if a > amp {
                amp = a;
            }
        }
        if (amp as f64) < 1e-4 {
            self.flux_follow *= 0.99;
            self.last_v = None;
            writeln!(out, "{{\"b\":[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0],\"o\":0.0,\"e\":[]}}")?;
            return Ok(());
        }

        self.peak = (self.peak * 0.9985).max(amp as f64).max(0.02);
        let scale_norm = 0.5 / self.peak;

        let lv = self.meters();
        let (low, body, noise, hat) = self.flux_bands(scale_norm);
        let total = 1.25 * low + body + noise + 0.6 * hat;
        self.flux_follow = (self.flux_follow * 0.995).max(total).max(0.02);

        let mut events: Vec<String> = Vec::with_capacity(4);
        let k = self.tr_k.update(low, t);
        let s = self.tr_s.update(body.min(noise * 1.2), t);
        let h = self.tr_h.update(hat, t);

        if s > 0.0 {
            events.push(format!("[\"s\",{}]", round_dp(s, 2)));
            self.last_snare = t;
        }
        if k > 0.0 {
            events.push(format!("[\"k\",{}]", round_dp(k, 2)));
            self.last_kick = t;
        }
        if h > 0.0 && (t - self.last_snare) > 0.05 && (t - self.last_kick) > 0.04 {
            events.push(format!("[\"h\",{}]", round_dp(h, 2)));
        }

        self.tick += 1;
        let v_out = if self.tick % 2 == 1 {
            self.last_v
        } else {
            // Lead tone
            let (y, e_lead, e_all) = self.band_signal_2048(scale_norm, true);
            let ratio = e_lead / e_all.max(1e-12);
            let (mut hz, clar) = self.nsdf_pitch(&y, LEAD_LO, LEAD_HI);
            let ok = hz > 0.0 && clar >= LEAD_CLARITY && ratio >= 0.12 && e_all > 1e-3;
            let cur_v = if ok {
                let (lh, lt) = self.lead_last;
                if lh > 0.0 && (t - lt) < 0.1 {
                    for mult in [2.0, 0.5] {
                        if ((hz * mult / lh).log2()).abs() < 0.1 {
                            hz *= mult;
                            break;
                        }
                    }
                }
                if self.lead_hist.len() == 3 {
                    self.lead_hist.pop_front();
                }
                self.lead_hist.push_back(hz);
                let mut sorted: Vec<f64> = self.lead_hist.iter().copied().collect();
                sorted.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
                let med = if sorted.len() % 2 == 1 {
                    sorted[sorted.len() / 2]
                } else {
                    0.5 * (sorted[sorted.len() / 2 - 1] + sorted[sorted.len() / 2])
                };
                self.lead_last = (med, t);
                let pos = clamp((med / LEAD_LO).log2() / (LEAD_HI / LEAD_LO).log2(), 0.0, 1.0);
                let val = (round_dp(pos, 3), round_dp(clar, 2));
                self.last_v = Some(val);
                Some(val)
            } else {
                self.lead_hist.clear();
                self.last_v = None;
                None
            };

            // Bass notes
            let (yb, e_b, e_all_b) = self.band_signal_2048(scale_norm, false);
            let (bhz, bclar) = self.nsdf_pitch(&yb, BASS_LO, BASS_HI);
            let b_ratio = e_b / e_all_b.max(1e-12);
            if bhz > 0.0 && bclar >= 0.85 && b_ratio >= 0.25 {
                self.bass_gone = 0;
                if self.bass_cand > 0.0 && (12.0 * (bhz / self.bass_cand).log2()).abs() < 0.7 {
                    self.bass_cand_n += 1;
                } else {
                    self.bass_cand = bhz;
                    self.bass_cand_n = 1;
                }
                if self.bass_cand_n >= 2 {
                    let moved = self.bass_hz == 0.0
                        || (12.0 * (self.bass_cand / self.bass_hz).log2()).abs() >= 0.8;
                    if moved && (t - self.bass_t) > 0.08 {
                        let pos = clamp((self.bass_cand / BASS_LO).log2() / (BASS_HI / BASS_LO).log2(), 0.0, 1.0);
                        events.push(format!(
                            "[\"b\",{},{}]",
                            round_dp(clamp(b_ratio, 0.2, 1.0), 2),
                            round_dp(pos, 3)
                        ));
                        self.bass_hz = self.bass_cand;
                        self.bass_t = t;
                    }
                }
            } else {
                self.bass_gone += 1;
                self.bass_cand_n = 0;
                if self.bass_gone > 9 {
                    self.bass_hz = 0.0;
                }
            }
            cur_v
        };

        let o_val = round_dp(clamp(total / self.flux_follow, 0.0, 1.5), 3);
        write!(out, "{{\"b\":[")?;
        for i in 0..NBANDS {
            if i > 0 {
                out.write_all(b",")?;
            }
            write!(out, "{}", lv[i])?;
        }
        write!(out, "],\"o\":{},\"e\":[{}]", o_val, events.join(","))?;
        if let Some((vp, vc)) = v_out {
            write!(out, ",\"v\":[{},{}]", vp, vc)?;
        }
        writeln!(out, "}}")?;
        Ok(())
    }
}

fn read_exact_opt<R: Read>(r: &mut R, buf: &mut [u8]) -> Option<()> {
    let mut got = 0;
    while got < buf.len() {
        match r.read(&mut buf[got..]) {
            Ok(0) => return None,
            Ok(n) => got += n,
            Err(e) if e.kind() == io::ErrorKind::Interrupted => continue,
            Err(_) => return None,
        }
    }
    Some(())
}

fn skip_wav_header<R: Read>(r: &mut R) -> Option<Vec<u8>> {
    let mut head = [0u8; 4];
    read_exact_opt(r, &mut head)?;
    if &head != b"RIFF" {
        return Some(head.to_vec());
    }
    let mut skip4 = [0u8; 4];
    read_exact_opt(r, &mut skip4)?;
    read_exact_opt(r, &mut skip4)?; // WAVE
    loop {
        let mut cid = [0u8; 4];
        let mut sz = [0u8; 4];
        read_exact_opt(r, &mut cid)?;
        read_exact_opt(r, &mut sz)?;
        let n = u32::from_le_bytes(sz) as usize;
        if &cid == b"data" {
            return Some(Vec::new());
        }
        let mut discard = vec![0u8; n + (n & 1)];
        read_exact_opt(r, &mut discard)?;
    }
}

fn which_exists(cmd: &str) -> bool {
    if let Ok(paths) = env::var("PATH") {
        for p in env::split_paths(&paths) {
            let full = p.join(cmd);
            if full.is_file() {
                return true;
            }
        }
    }
    false
}

fn open_capture() -> Result<Child, String> {
    if which_exists("parec") {
        return Command::new("parec")
            .args([
                "--device=@DEFAULT_MONITOR@",
                "--format=s16le",
                &format!("--rate={SR_U32}"),
                "--channels=1",
                "--latency-msec=20",
                "--property=application.name=zenkai-visualizer",
                "--property=node.passive=true",
                "--property=stream.monitor=true",
            ])
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
            .map_err(|e| format!("parec spawn failed: {e}"));
    }
    if which_exists("pw-record") {
        return Command::new("pw-record")
            .args([
                "-P", "stream.capture.sink=true",
                "-P", "application.name=zenkai-visualizer",
                "-P", "node.passive=true",
                "-P", "stream.monitor=true",
                "--format", "s16",
                "--rate", &SR_U32.to_string(),
                "--channels", "1",
                "-",
            ])
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
            .map_err(|e| format!("pw-record spawn failed: {e}"));
    }
    Err("neither parec (pipewire-pulse / pulseaudio-utils) nor pw-record found".to_string())
}

fn run_stream<R: Read>(
    stream: &mut R,
    an: &mut Analyzer,
    realtime: bool,
    t0: Instant,
    frames: &mut u64,
    out: &mut BufWriter<io::StdoutLock<'_>>,
) -> io::Result<()> {
    let Some(mut pending) = skip_wav_header(stream) else {
        return Ok(());
    };
    let nbytes = HOP * 2;
    let mut raw = vec![0u8; nbytes];
    let mut hop = [0.0f32; HOP];
    loop {
        let p_len = pending.len().min(nbytes);
        if p_len > 0 {
            raw[..p_len].copy_from_slice(&pending[..p_len]);
            pending.clear();
        }
        if read_exact_opt(stream, &mut raw[p_len..]).is_none() {
            break;
        }
        for i in 0..HOP {
            let s = i16::from_le_bytes([raw[2 * i], raw[2 * i + 1]]);
            hop[i] = (s as f32) / 32768.0;
        }
        if let Err(e) = an.process_and_write(&hop, out) {
            if e.kind() == io::ErrorKind::BrokenPipe {
                return Err(e);
            }
            return Err(e);
        }
        out.flush()?;
        *frames += 1;
        if realtime {
            let target = Duration::from_secs_f64((*frames as f64) * (HOP as f64) / SR);
            let elapsed = t0.elapsed();
            if target > elapsed {
                thread::sleep(target - elapsed);
            }
        }
    }
    Ok(())
}

fn main() {
    let mut file_arg: Option<String> = None;
    let mut realtime = false;
    let mut args = env::args().skip(1);
    while let Some(a) = args.next() {
        match a.as_str() {
            "--file" => file_arg = args.next(),
            "--realtime" => realtime = true,
            "--engine" => { let _ = args.next(); } // accepted for 100% CLI drop-in compatibility
            _ => {}
        }
    }

    eprintln!("zenkai-analyzer: engine rust");
    let mut an = Analyzer::new();
    let stdout = io::stdout();
    let mut out = BufWriter::new(stdout.lock());
    let mut frames: u64 = 0;
    let t0 = Instant::now();

    if let Some(path) = file_arg {
        let f = match File::open(&path) {
            Ok(f) => f,
            Err(e) => {
                eprintln!("zenkai-analyzer: failed to open {path}: {e}");
                std::process::exit(2);
            }
        };
        let mut reader = BufReader::new(f);
        let _ = run_stream(&mut reader, &mut an, realtime, t0, &mut frames, &mut out);
        return;
    }

    loop {
        let mut child = match open_capture() {
            Ok(c) => c,
            Err(e) => {
                eprintln!("zenkai-analyzer: {e}");
                std::process::exit(3);
            }
        };
        if let Some(mut cap_out) = child.stdout.take() {
            if let Err(e) = run_stream(&mut cap_out, &mut an, realtime, t0, &mut frames, &mut out) {
                let _ = child.kill();
                let _ = child.wait();
                if e.kind() == io::ErrorKind::BrokenPipe {
                    return;
                }
            }
        }
        let _ = child.kill();
        let _ = child.wait();
        if frames == 0 {
            eprintln!("zenkai-analyzer: the audio capture gave no data");
            std::process::exit(4);
        }
        thread::sleep(Duration::from_secs(1));
    }
}
