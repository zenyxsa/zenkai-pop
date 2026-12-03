<div align="center">

<h1>Zenkai Pop</h1>

<img src="assets/banner.svg" alt="Zenkai Pop" width="100%">

<br><br>

<img src="assets/highlights.svg" alt="Phone control center, Zenkai Pad equalizer, Edit Desktop, shader wallpaper transitions, two lockscreens, installs from a bare Arch" width="82%">

<br>

[Showcase](#showcase) &nbsp;|&nbsp; [What's New](#whats-new) &nbsp;|&nbsp; [What makes it different](#different) &nbsp;|&nbsp; [Requirements](#requirements) &nbsp;|&nbsp; [Installation](#installation) &nbsp;|&nbsp; [Keybinds](#keybinds) &nbsp;|&nbsp; [Troubleshooting](#troubleshooting)

<br>

<div align="left">

> **Zenkai Pop** — A custom, fluid Quickshell + Hyprland desktop shell with phone control center, animated audio widgets, hardware-accelerated video engine, and deep customization. Maintained by [zenyxsa](https://github.com/zenyxsa).

</div>

<br>

<img src="assets/showcase-desktop-ventilator.jpg" alt="Zenkai Pop desktop with Islands bar, Palette widget, User card, and Ventilator audio visualizer" width="100%">

<sub>Zenkai Pop desktop running the Islands bar, profile card, live palette editor, and real-time Ventilator waveform shader on Hyprland.</sub>

</div>

<img src="assets/divider.svg" alt="" width="100%">

<h2 id="showcase"><img src="assets/tag-showcase.svg" alt="Showcase" height="80"></h2>

<table>
<tr>
<td width="50%" valign="top">
<img src="assets/showcase-bongo-lyrics.jpg" alt="Bongo Cat music widget with live synced lyrics and Ventilator visualizer" width="100%">
<br><b>Music Widget: Bongo Cat & Live Lyrics</b><br>
Interactive Bongo Cat drums to the rhythm in the media popup and dock card. Paired with compact real-time synchronized lyrics and customizable audio visualizers (Ventilator, Ocean, Tide, Sekai).
</td>
<td width="50%" valign="top">
<img src="assets/showcase-intel-vaapi.jpg" alt="Wallpaper & Hardware decode settings with Intel VA-API detection" width="100%">
<br><b>Live Wallpaper Engine: GPU, VA-API &amp; CPU Switcher</b><br>
1-click switching between <b>Intel VA-API</b>, <b>Dedicated GPU</b>, and <b>CPU (Software)</b> powered by <code>mpvpaper</code>, with independent rendering/decoding, hybrid-laptop NVIDIA isolation, and live diagnostics.
</td>
</tr>
<tr>
<td width="50%" valign="top">
<img src="assets/showcase-dock-styles.jpg" alt="Dock customization settings with Glass and Shelf styles" width="100%">
<br><b>Dock & Bar Styles: Glass, Shelf & Islands</b><br>
Fine-tune your layout with <b>Glass</b> (frosted glassmorphism) and <b>Shelf</b> (floating rim tray) docks, alongside <b>Islands</b> and <b>Glass</b> bar styles with auto-hide, smart-hide, and reveal zones.
</td>
<td width="50%" valign="top">
<img src="assets/showcase-phone-views.jpg" alt="Edit Desktop mode with Phone styles (iPhone, Island, Android)" width="100%">
<br><b>Edit Desktop & Mobile Layouts</b><br>
Press <kbd>Super</kbd> + <kbd>Shift</kbd> + <kbd>E</kbd> to customize your desktop live. Switch between <b>iPhone</b>, <b>iPhone Island</b>, and <b>Android</b> phone shells for your Quick Panel and Settings.
</td>
</tr>
</table>

<img src="assets/divider.svg" alt="" width="100%">

<h2 id="whats-new">✨ What's New in Zenkai Pop</h2>

<table>
<tr>
<td width="50%" valign="top">
<b>🐱 Animated Bongo Cat & Synced Lyrics</b>
<ul>
  <li><b>Rhythm Bongo Cat</b>: Animated responsive cat paws drumming to your music in the <b>Media Popup</b> and <b>Dock Media Card</b>. Reacts directly to playback status and audio beat pulses.</li>
  <li><b>Live Compact Lyrics</b>: Synced multi-source lyrics (LyricsPlus, NetEase, LRCLIB, QQ Music, Kugou) right inside the media player card with auto-scrolling and current line highlighting.</li>
</ul>
</td>
<td width="50%" valign="top">
<b>⚡ GPU-Aware Live Wallpaper Engine</b>
<ul>
  <li><b>1-Click Engine Mode</b>: Switch effortlessly between <b>Intel VA-API</b>, <b>Dedicated GPU</b>, and <b>CPU (Software)</b> in <i>Settings &gt; Desktop &gt; Live Wallpaper Engine</i>, with expandable advanced profiles, Vulkan/OpenGL/VA-API/NVDEC controls, and live process diagnostics.</li>
  <li><b>Hybrid-Laptop NVIDIA Isolation</b>: Explicit <code>gpu-hwdec-interop=vaapi</code> and Mesa EGL/Vulkan isolation keep <code>mpvpaper</code> on Intel <code>/dev/dri/renderD128</code> with zero NVIDIA FDs or <code>libcuda.so</code> initialization, with graceful fallback on unsupported codecs.</li>
</ul>
</td>
</tr>
<tr>
<td width="50%" valign="top">
<b>🏎️ Low-End Optimization & Smooth Animations</b>
<ul>
  <li><b>Unified Animation Curve</b>: Zero-stutter single-phase <code>OutCubic</code> transitions tailored for low-spec machines—no jarring abrupt stops.</li>
  <li><b>Dynamic Performance Scaling</b>: Centralized <code>animMs</code> and <code>animScale</code> multipliers, 1x/2x FBO oversampling, and automatic visibility gating to eliminate background GPU draw calls.</li>
</ul>
</td>
<td width="50%" valign="top">
<b>🌊 New GLSL Audio Visualizers</b>
<ul>
  <li><b>Ventilator</b>: High-energy electric zigzag waveform shader reacting dynamically to live audio amplitudes.</li>
  <li><b>Ocean Waves</b>: Gentle chromatic fluid wave ripple shader with multi-frequency spectrum displacement.</li>
  <li>Full support for Sekai keycap bars, Tide, and end4 custom shader ports.</li>
</ul>
</td>
</tr>
<tr>
<td width="50%" valign="top">
<b>📱 Mobile Phone Form Factors</b>
<ul>
  <li><b>Phone Styles</b>: Toggle between <b>iPhone</b> (classic notch), <b>iPhone Island</b> (Dynamic Island pill), and <b>Android</b> (centered punch-hole camera & slab chassis).</li>
  <li>Fluid 2.5D perspective bounce animations when summoning Quick Panel or rotating into landscape Settings.</li>
</ul>
</td>
<td width="50%" valign="top">
<b>🎨 Modern Dock & Bar Designs</b>
<ul>
  <li><b>Bar Styles</b>: Choose between <b>Islands</b> (isolated floating capsules), <b>Glass</b> (frosted blur), Float, Straight, Transparent, and Capsule.</li>
  <li><b>Dock Styles</b>: Choose between <b>Glass</b> (translucent frosted bar) and <b>Shelf</b> (sleek dock tray with accent edge), plus auto-hide, smart-hide, and custom reveal thresholds.</li>
</ul>
</td>
</tr>
<tr>
<td valign="top">
<b>🌡️ CPU Temperature in the Usage Pill</b>
<ul>
  <li><b>Live die temperature</b>: Shown as the 3rd reading in the bar's CPU &amp; RAM pill, and promoted to a matching <b>TEMP</b> plate and 10-segment gauge in the popup alongside Processor and Memory.</li>
  <li><b>Reads the right sensor</b>: Prefers the package/die label (<code>Package id 0</code> on Intel <code>coretemp</code>, <code>Tctl</code>/<code>Tdie</code> on AMD <code>k10temp</code>/<code>zenpower</code>), falls back to <code>acpitz</code> or any readable hwmon chip, and hides the figure entirely on machines with no sensor.</li>
  <li><b>Its own alert threshold</b>: Settings &gt; Bar &gt; <i>CPU temp alert at</i> (85 °C by default, 0 = off) turns the thermometer red when the chip runs hot.</li>
</ul>
</td>
</tr>
</table>

<img src="assets/divider.svg" alt="" width="100%">

<h2 id="different"><img src="assets/tag-different.svg" alt="What makes it different" height="80"></h2>

Most shells pick one look and theme it. Zenkai Pop starts from a single cohesive design language, applies it to everything, and adds creative features:

<table>
<tr>
<td width="50%" valign="top"><b>One block, everywhere</b><br>Every pill, key, card and popup is an outline, a thin cream ring, a fill and a hard shadow straight down, like a keycap that sinks when you press it. Nothing looks bolted on.</td>
<td width="50%" valign="top"><b>The shell is a phone</b><br>The Quick Panel, Settings and the app launcher are phones. Settings is the same phone rotating into landscape. Things pop up when they turn on and get swallowed when they turn off, instead of fading.</td>
</tr>
<tr>
<td valign="top"><b>Zenkai Pad</b><br>An equalizer designed as hardware: a 10-band EQ (EasyEffects) with a D-pad for picking a band, face buttons for save, undo and auto, and preset cartridges you slot in at the top.</td>
<td valign="top"><b>Edit Desktop</b><br>A full-screen layout editor built from the same blocks, with tabs for Widgets, Bar, Dock, Views, Theme and Presets. Left click adds or edits, right click removes, drag moves.</td>
</tr>
<tr>
<td valign="top"><b>Presets that survive updates</b><br>Wearing an old preset doesn't drag in widgets that were added later. Lockscreen style, folder paths and other machine-specific choices are left alone. Wore the wrong one, or deleted one? There's an Undo for both.</td>
<td valign="top"><b>Themes with personality</b><br>Six character-unit themes (Virtual Singer, Leo/need, MORE MORE JUMP!, Vivid BAD SQUAD, Wonderlands×Showtime, Nightcord at 25:00), Monochrome, Wallpaper (matugen) and a Custom palette, each in Light, Dark and Darker. They reach window borders, GTK, Qt and KDE colours, the terminal and Discord.</td>
</tr>
<tr>
<td valign="top"><b>Shader wallpaper transitions</b><br>Ring, Iris, Star (it spins), Blocks, Flash, Fade and Random. The bands cover the whole desktop, then reveal the new wallpaper, in your theme's colours. The same transition plays into and out of the lockscreen.</td>
<td valign="top"><b>Two lockscreens</b><br>Gacha, and Calendar: a poster with three frames cut from your wallpaper, the clock as four keycaps, a month card and two-press Restart / Shut down keys. Hold <kbd>Ctrl</kbd> and Enter becomes Sleep. While locked, the desktop sleeps: widgets are freed, cava and video wallpapers stop, and everything wakes up one by one on unlock.</td>
</tr>
<tr>
<td valign="top"><b>A dock with real tools</b><br>Search, Files (Music, Pictures, Videos, Documents, Trash, with video thumbnails), Clipboard, Timer, a media card with seeking, and the Shelf: a drag-and-drop tray where items become polaroids, vinyls, books, folders and notes held with tape.</td>
<td valign="top"><b>Music that feels alive</b><br>A media pill with a live wave, an animated Bongo Cat drummer, compact synced lyrics, and customizable GPU shaders (Ventilator, Ocean, Tide, Sekai). Word-by-word lyric highlighting with multi-source fallback.</td>
</tr>
<tr>
<td valign="top"><b>Discord voice</b><br>A bar pill and popup showing who is in the call, who is speaking, mute and deafen, through a small Vencord companion plugin. Optional; run <code>zenkaipop/scripts/discordVoice/vencord-companion/install.sh</code> to add the plugin.</td>
<td valign="top"><b>Configure without config files</b><br>Drag screens around a to-scale Displays layout and set resolution, scale and refresh rate. Set keyboard layouts with a bar switcher. Open a cheatsheet that builds itself from your Hyprland bind descriptions. Tune night light, gamma and brightness, and get a reload popup that shows shell errors.</td>
</tr>
<tr>
<td valign="top"><b>A full desktop</b><br>On-screen display, polkit prompt, notifications, screen snip (region, OCR to clipboard, Google Lens, screen record, colour picker), Game Mode, Focus Mode, Overview, on-screen keyboard and a welcome tour. Bar and dock work on any edge in multiple styles: Float, Straight, Transparent, Capsule, Islands, Glass, and Shelf.</td>
<td valign="top"><b>An installer for a bare system</b><br><code>./install.sh</code> turns a minimal Hyprland install into the complete desktop: packages, fonts, services, groups, the shell and a ready Hyprland config, with backups and a one-command restore.</td>
</tr>
</table>

<img src="assets/divider.svg" alt="" width="100%">

<h2 id="requirements"><img src="assets/tag-requirements.svg" alt="Requirements" height="80"></h2>

| Need | Notes |
|---|---|
| **Arch-based distro** (Arch, CachyOS, EndeavourOS) | The installer uses `pacman` and the AUR |
| **Hyprland 0.55+** | The config is **Lua** (`hyprland.lua`); older versions can't read it |
| **Quickshell** | `quickshell` or `quickshell-git` |
| **Qt 6.7+** | Shaders ship built for Qt 6.12. On older Qt the installer rebuilds them once (needs `qt6-shadertools`) |
| **A normal user with `sudo`** | Don't run the installer as root |
| **An AUR helper** (`yay` or `paru`) | The installer can build `yay-bin` for you if you have none |

> [!IMPORTANT]
> GPU drivers are **never** touched by the installer. Install your own (especially Intel/NVIDIA/AMD) before you start.

<details>
<summary><b>Core packages</b> (the shell can't start without these)</summary>
<br>

`hyprland` `quickshell` `qt6-base` `qt6-declarative` `qt6-multimedia-ffmpeg` `qt6-svg` `qt6-imageformats` `qt6-wayland` `qt6-shadertools` `dbus` `polkit` `mesa` `pipewire` `wireplumber` `pipewire-pulse` `libpulse` `networkmanager` `bluez` `bluez-utils` `upower` `power-profiles-daemon` `libnotify` `wl-clipboard` `jq` `curl` `git` `xdg-utils` `xdg-user-dirs` `fontconfig` `python` `python-numpy` `ttf-material-symbols-variable`

</details>

<details>
<summary><b>Feature packages</b></summary>
<br>

| For | Packages |
|---|---|
| Themes | `matugen` `adw-gtk-theme` `dconf` `glib2` `xorg-xrdb` |
| Music & Visualizers | `cava` `easyeffects` |
| Screenshots, OCR, recording | `grim` `slurp` `swappy` `tesseract` `tesseract-data-eng` `imagemagick` `wf-recorder` `ffmpeg` `hyprpicker` |
| Clipboard, emoji, typing | `cliphist` `wtype` |
| Night light, brightness | `hyprsunset` `brightnessctl` `ddcutil` |
| Dialogs, terminal | `zenity` `kitty` |
| Wi-Fi / Bluetooth "Advanced" buttons | `plasma-nm` `kde-cli-tools` `blueman` |
| Sounds, updates | `libcanberra` `sound-theme-freedesktop` `pacman-contrib` |
| Media keys | `playerctl` |

</details>

<details>
<summary><b>Desktop layer</b> (skip with <code>--no-desktop-layer</code> if you already have a desktop)</summary>
<br>

`xorg-xwayland` `xdg-desktop-portal` `xdg-desktop-portal-hyprland` `xdg-desktop-portal-gtk` `gvfs` `adwaita-icon-theme` `noto-fonts` `noto-fonts-cjk` `noto-fonts-emoji` `ttf-jetbrains-mono-nerd` `gnome-keyring` `libsecret` `pipewire-alsa`, plus a file manager (Dolphin on KDE, Thunar otherwise) and `qt6ct` where nothing else themes Qt.

The portals are what make screen sharing work in Discord, browsers and OBS.

</details>

<details>
<summary><b>Optional</b> (<code>--with-optional</code>)</summary>
<br>

`python-aubio` `songrec` (song recognition), `mpvpaper` (video wallpapers), `libva-utils` (`vainfo` for Intel VA-API detection), `nwg-displays`, `hypridle`, `nodejs` `pnpm` (Vencord plugin build), `cloudflare-warp-bin`

</details>

<details>
<summary><b>Fonts and services</b></summary>
<br>

**Fonts:** Google Sans Flex (the installer fetches it into `~/.local/share/fonts`) and Material Symbols Rounded for icons.

**Services the installer enables:** `NetworkManager`, `bluetooth`, `upower`, `power-profiles-daemon`, and the PipeWire user services (`pipewire`, `pipewire-pulse`, `wireplumber`). You are also added to the `video` group.

</details>

<img src="assets/divider.svg" alt="" width="100%">

<h2 id="installation"><img src="assets/tag-installation.svg" alt="Installation" height="80"></h2>

### 1. Install

```bash
curl -fsSL https://raw.githubusercontent.com/zenyxsa/zenkai-pop/main/get.sh | bash
```

That is the whole install. It downloads Zenkai Pop, then does three jobs:

1. **Dependencies:** packages (repos and AUR), Google Sans Flex, services, groups.
2. **The shell:** copied to `~/.config/quickshell/zenkaipop` (an older copy is kept as `.bak-<time>`).
3. **Hyprland:** a ready Lua config in `~/.config/hypr` (keybinds, rules, autostart, idle lock) and a `monitors.lua` made for the screens connected right now. Inside a running Hyprland it picks the highest refresh rate your screen offers at its preferred size.

> [!WARNING]
> Run it as your normal user, not root. It calls `sudo` itself where needed.

Want to look first? Add `--dry-run`: it prints everything it would do and changes nothing.

```bash
curl -fsSL https://raw.githubusercontent.com/zenyxsa/zenkai-pop/main/get.sh | bash -s -- --dry-run
```

Options go after the command (see [Installer options](#installer-options)), for example `--yes` or `--hypr merge`.

<details>
<summary>Prefer to clone it yourself?</summary>

```bash
git clone https://github.com/zenyxsa/zenkai-pop.git
cd zenkai-pop
./install.sh --dry-run      # look first
./install.sh                # install
```

```
install.sh   install-deps.sh   check-deps.sh
hypr/        Hyprland (Lua) config
zenkaipop/    the shell itself
```

</details>

### 2. Start it

Log out and back in, choosing the plain **Hyprland** session (**not** "uwsm"). The shell starts by itself. Inside an already running Hyprland the installer offers to reload and start it for you.

### 3. Check everything

```bash
curl -fsSL https://raw.githubusercontent.com/zenyxsa/zenkai-pop/main/get.sh | bash -s -- --check
```

It is read-only: it lists what is installed and what is missing, and changes nothing.

### Installer options

| Option | What it does |
|---|---|
| `--dry-run` | Show everything, change nothing |
| `--yes` | No questions |
| `--hypr full` | Install the preconfigured Hyprland config (default on a new setup) |
| `--hypr merge` | **Keep your config**, only add a small `zenkaipop_session` file |
| `--hypr skip` | Don't touch Hyprland at all |
| `--kitty keep` | Keep the current Kitty theme choice and report problems with an existing integration |
| `--kitty enable` | Opt in to Zenkai Pop's Kitty colours after validating the configuration |
| `--restore-kitty` | Remove Zenkai Pop's Kitty integration and exit |
| `--no-deps` | Only copy files, install no packages |
| `--rice DIR` | Install a different copy of the `zenkaipop` folder |
| `--restore` | Put back the Hyprland config backed up by the last run |
| `-- <options>` | Pass options on to `install-deps.sh` |

`install-deps.sh` extras (pass them after `--`): `--core-only`, `--with-optional`, `--no-desktop-layer`, `--gpu amd|intel|nvidia|skip`, `--ddc`, `--file-manager dolphin|thunar|none`, `--no-update`, `--no-aur`.

```bash
./install.sh --hypr merge                          # I already have a Hyprland config
./install.sh -- --with-optional --gpu intel        # everything, Intel GPU (VA-API ready)
./install.sh --yes -- --core-only                  # bare minimum, no questions
```

### Safety

- Your old Hyprland config is moved to `~/.config/hypr.zenkaipop-backup-<time>`, **never deleted**. `./install.sh --restore` brings it back.
- Your `monitors.lua`, `workspaces.lua`, `zenkaipop_overrides.lua` and `custom/` folder are carried over.
- `monitors.lua` is **never shipped**. It is generated for your screens, so a config written for someone else's monitors can't give you a black screen.
- A mistake in any config file is written to `~/.cache/zenkaipop/hypr-errors.log`; the other files still load.

### Updating

Run the install command again. Settings and state live in `~/.local/state/zenkaipop`, so your choices are kept. If you cloned the repo instead, `git pull` and run `./install.sh` again.

### Kitty colours

Colour sync requires **Kitty 0.47 or newer**. If Kitty cannot be checked safely, enabling and syncing are refused without changing your config or palette. Revert remains available, including after Kitty is uninstalled.

Kitty sync is opt-in. Use `./install.sh --kitty enable`, **Settings → Desktop → App colours → kitty**, or `qs -c zenkaipop ipc call apptheme apply kitty`. Repeat installs keep your choice.

### Plugins

A plugin is a desktop widget, an entry in the bar with a card under it, or both, kept in its own folder: put one in `~/.config/zenkaipop/plugins/`, run `qs -c zenkaipop ipc call plugins reload`, then add its widget from Edit Desktop and switch its bar entry on in Settings > Bar > Modules.

<!-- plugin-list -->
| Plugin | What it adds |
| ------ | ------------ |
| [Tailscale](https://github.com/masshirodev/sekaipop-tailscale) | A bar entry with whether this machine is on your tailnet and how many devices are up (`5/6`); a click lists every device with a status dot and copies its IP. The same list as a desktop widget. |
<!-- /plugin-list -->

Made one? Give its repository the GitHub topic [`zenkaipop-plugin`](https://github.com/topics/zenkaipop-plugin) and open a pull request adding it to the list above.

<img src="assets/divider.svg" alt="" width="100%">

<h2 id="keybinds"><img src="assets/tag-keybinds.svg" alt="Keybinds" height="80"></h2>

Press <kbd>Super</kbd> + <kbd>/</kbd> any time for the full list, grouped.

To change one, open **Settings > Hyprland > Keybinds** (or `qs -c zenkaipop ipc call keybinds toggle`): a keyboard slab shows what is on every key. Pick an action, press **Press keys**, then press the new keys.

| Keys | Action |
|---|---|
| <kbd>Super</kbd> (tap) or <kbd>Super</kbd> + <kbd>A</kbd> | Apps (launcher phone) |
| <kbd>Super</kbd> + <kbd>N</kbd> | Quick Panel |
| <kbd>Super</kbd> + <kbd>Tab</kbd> | Overview |
| <kbd>Super</kbd> + <kbd>I</kbd> | Settings |
| <kbd>Super</kbd> + <kbd>/</kbd> | Cheatsheet |
| <kbd>Super</kbd> + <kbd>K</kbd> | On-screen keyboard |
| <kbd>Super</kbd> + <kbd>M</kbd> | Equalizer (Zenkai Pad) |
| <kbd>Super</kbd> + <kbd>G</kbd> | Game Mode |
| <kbd>Super</kbd> + <kbd>Shift</kbd> + <kbd>E</kbd> | Edit Desktop |
| <kbd>Super</kbd> + <kbd>Shift</kbd> + <kbd>F</kbd> | Focus Mode |
| <kbd>Ctrl</kbd> + <kbd>Super</kbd> + <kbd>T</kbd> | Wallpaper picker |
| <kbd>Ctrl</kbd> + <kbd>Super</kbd> + <kbd>Alt</kbd> + <kbd>T</kbd> | Random wallpaper |
| <kbd>Ctrl</kbd> + <kbd>Super</kbd> + <kbd>Shift</kbd> + <kbd>T</kbd> | Theme picker |
| <kbd>Ctrl</kbd> + <kbd>Super</kbd> + <kbd>Shift</kbd> + <kbd>D</kbd> | Dark mode toggle |
| <kbd>Ctrl</kbd> + <kbd>Super</kbd> + <kbd>R</kbd> | Restart the shell |
| <kbd>Super</kbd> + <kbd>L</kbd> | Lock |
| <kbd>Super</kbd> + <kbd>Shift</kbd> + <kbd>S</kbd> | Screen snip |
| <kbd>Super</kbd> + <kbd>Shift</kbd> + <kbd>X</kbd> | Character recognition (OCR) to clipboard |
| <kbd>Super</kbd> + <kbd>Shift</kbd> + <kbd>A</kbd> | Google Lens |
| <kbd>Super</kbd> + <kbd>Shift</kbd> + <kbd>R</kbd> | Record region |
| <kbd>Super</kbd> + <kbd>V</kbd> / <kbd>Super</kbd> + <kbd>.</kbd> | Clipboard history / emoji |

Volume and brightness keys go through the shell's on-screen display.

<img src="assets/divider.svg" alt="" width="100%">

<h2 id="troubleshooting"><img src="assets/tag-troubleshooting.svg" alt="Troubleshooting" height="80"></h2>

| Problem | Try |
|---|---|
| Shell doesn't start | Run `qs -c zenkaipop log`, and make sure you logged into the plain **Hyprland** session, not uwsm |
| "Failed to load configuration" after an update ("... is not a type" for something the file declares) | Restart the shell, don't reload it: **Restart shell** on the error card, or `qs kill -c zenkaipop; qs -c zenkaipop -d`. A reload stays inside the same process, which can hold on to the old files' state |
| Black screen after install | `./install.sh --restore`, then read `~/.cache/zenkaipop/hypr-errors.log` |
| Icons are missing | Install `ttf-material-symbols-variable`, then `fc-cache -f` |
| Shaders or transitions don't draw | Qt older than 6.12 needs the shaders rebuilt: `bash ~/.config/quickshell/zenkaipop/shaders/compile-shaders.sh` (needs `qt6-shadertools`) |
| Hyprland rejected part of the config | `hyprctl configerrors` shows what it refused to load |
| Something is missing | Run `./check-deps.sh`; it lists every missing package and QML module |

<img src="assets/divider.svg" alt="" width="100%">

<h2 id="credits"><img src="assets/tag-credits.svg" alt="License and notices" height="80"></h2>

> [!CAUTION]
> The region selector's **search** action uploads the cropped screenshot to `uguu.se` before opening Google Lens. Don't use it on anything private.

**Zenkai Pop** — Copyright (C) 2026 [zenyxsa](https://github.com/zenyxsa) · Distributed under **GNU General Public License v3.0 (GPL-3.0)**. See [LICENSE](LICENSE).

**Third-Party Licenses & Runtime Dependencies**

- **GPL-3.0 components**: Portions derived from `dots-hyprland` (Hyprland configuration and Anti-Flashbang shaders) and GPL-3.0 shell modules remain distributed under **GPL-3.0**.
- **MIT components**: [emojibase](https://github.com/milesj/emojibase) emoji dataset (**MIT**).
- **Runtime stack & services**: [Quickshell](https://quickshell.org), [Hyprland](https://hyprland.org), [matugen](https://github.com/InioX/matugen), Material Symbols, Google Sans Flex, [Open-Meteo](https://open-meteo.com), and public lyrics endpoints.

Character themes and names are fan references to *Project SEKAI COLORFUL STAGE! feat. Hatsune Miku*. This is an unofficial fan project, not affiliated with SEGA, Colorful Palette or Crypton Future Media. Wallpapers shown in the screenshots belong to their original artists.

<img src="assets/divider.svg" alt="" width="100%">
