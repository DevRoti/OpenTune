# What actually helps: research notes (Nov 2026)

This file is the evidence behind every OpenTune tweak. Most "optimizer" claims online come from blogs and forums, not controlled tests, so each verdict says how strong its evidence is.

## Verdicts

| Tweak | Verdict | Evidence | What OpenTune does |
|---|---|---|---|
| Standby-list purge (ISLC method) | **Helps only when memory is tight**: a big standby cache *and* almost no free RAM. With 16 GB+ it's often unneeded, and purging too often *adds* stutter. | Conditional consensus, no controlled tests | Boost purges once at start, then only past the ISLC thresholds (standby over 1 GB and free under 1 GB), at most once every 2 minutes |
| 0.5 ms timer resolution | **Can improve frame pacing in some games**; no gain in average FPS. Since Win10 2004 a timer request is per-process; on Win11 the `GlobalTimerResolutionRequests` setting makes it apply system-wide. | Mechanism is real, but no published latency benchmarks | Boost sets it; on Win11 it also turns on the global setting (reboot once) |
| Ultimate Performance plan | **Small or no gain**, and lower FPS in one test. **Harmful on dual-CCD Ryzen X3D** (7900X3D/7950X3D/9900X3D/9950X3D), which need Balanced + Game Mode for AMD's core parking. | Forum tests, AMD guidance | Boost skips the power plan on dual-CCD X3D and restores your old plan on Stop |
| Optimizations for windowed games | **Real latency gain** for DX10/11 games in windowed or borderless mode: it switches them to the flip model. May tear in some games. | Microsoft documentation | New tweak (edits only its own entry in the shared settings string) |
| HAGS | Mixed results. It's required for DLSS Frame Generation and can use ~1 GB extra VRAM. | Blogs, no rigorous tests | Kept, with an honest description |
| Disable mouse acceleration | Gives 1:1 aim; a standard competitive setting | Well established | Kept |
| Game DVR off | Removes background capture | Low cost, sensible | Kept |
| SysMain off | Windows already tunes it for SSDs. Only worth it if it causes disk spikes while gaming. | Mixed | Kept, description corrected |
| NetworkThrottlingIndex / SystemResponsiveness | **No measured latency benefit.** They mainly affect multimedia/audio scheduling and throughput. | Blur Busters technical thread | **Removed** |
| Turning off Memory Integrity (HVCI) | **The biggest measured FPS gain** (about 1–5% on average, up to 10–17% in some titles). It lowers protection against malicious drivers. **Valorant still runs:** Riot requires VBS/HVCI only for the *optional* on-demand mode, and otherwise Vanguard stays always-on as before. FACEIT enforces VBS only for some accounts (flagged or high-Elo). | Tom's Hardware, HotHardware benchmarks; Riot/FACEIT docs | Opt-in tweak with the warning in its description; Revert turns it back on. Not part of Boost. |
| Visual effects (VisualFXSetting) | Setting this value alone only changes the radio button in Settings, not the actual effects, and it has no FPS effect for games | Forum tests (SevenForums, MSFN) | **Removed** |
| Disable background apps (GlobalUserDisabled) | No confirmation that it still works on Windows 11 24H2+ | ElevenForum, Winaero | **Removed** |
| RAM speed (EXPO/XMP) | **One of the biggest free gains.** DDR5-6000 EXPO vs 4800 JEDEC: about 4–16% faster on a 7600X; up to +29% 1% lows in Hogwarts Legacy vs slower RAM | TechSpot/HUB, Buildzoid, TechPowerUp | "Check PC" shows the kit and reported speed and tells you how to verify it (Windows' DDR5 speed numbers are unreliable, so no automatic warning) |
| EXPO on Ryzen PRO CPUs | Not supported: AMD lists EXPO and PBO as unsupported on Ryzen PRO 7000 chips, with an official max of DDR5-5200 | [Elprocus spec summary](https://www.elprocus.com/amd-ryzen-7-pro-7745/) (one aggregator disagrees; AMD's page wasn't reachable to confirm) | "Check PC" suggests a manual DDR5-5200 setting instead of EXPO |
| Monitor on the motherboard / refresh rate below max | Common, huge FPS or smoothness loss | Tom's Hardware forums, Steam | "Check PC" detects both |
| Single-channel RAM | Large hit on older platforms; small on modern DDR5 CPUs | PC Gamer, TechSpot, Kingston | "Check PC" mentions it as INFO |
| "RAM cleaners" that trim every app's memory | Push apps into page faults, which causes more stutter | Well understood | Not added |
| Game Mode | Leave it on. Turning it off doesn't help on current Windows 11 builds. | Guides, forum reports | Not touched |

## What cuts input lag more than any Windows tweak (in-game settings)
1. **NVIDIA Reflex / AMD Anti-Lag**: shrinks the render queue. This is the biggest single latency reduction in GPU-bound games.
2. **Cap FPS a few frames below your refresh rate** (e.g. 237 on 240 Hz, 141 on 144 Hz) with **VRR (G-Sync/FreeSync) on** and **V-Sync off** in-game. An in-game cap tested lower latency than an uncapped game (24.3 ms vs 30.7 ms, one test).
3. **Avoid frame generation in competitive games**: it adds roughly 8–12 ms even with Reflex.
4. Check your Windows build: an October 2025 cumulative update (24H2/25H2 builds .6899+) caused widespread stutter reports.

## How to tell if it worked
Use **PresentMon / CapFrameX / NVIDIA FrameView**. Run the same scene three times with Boost off and three times with Boost on. Compare the **1% and 0.1% lows** and frame-time spikes, not average FPS. One run proves nothing.

## Sources
- Timer resolution: [vadyaravadim/timer-resolution-utility](https://github.com/vadyaravadim/timer-resolution-utility), [frozentweaks](https://frozentweaks.com/tweaks/timer-resolution-0-5-ms), [drxoptimizer](https://drxoptimizer.com/blog/timer-resolution-gaming), [ToolsLib blog](https://blog.toolslib.net/2026/05/30/windows-11-may-be-silently-causing-micro-stutters-in-your-games/)
- ISLC / standby list: [gHacks](https://www.ghacks.net/2018/10/29/remove-stutter-in-windows-10-games-with-intelligent-standby-list-cleaner/), [MakeUseOf](https://www.makeuseof.com/islc-ram-tool-from-the-ddu-developer-is-surprisingly-useful/), [Joltfly settings guide](https://joltfly.com/intelligent-standby-list-cleaner-settings-guide-max-fps/), [WindowsForum](https://windowsforum.com/news/islc-intelligent-standby-list-cleaner-quick-memory-fix-for-gaming-stutters.396034/)
- Power plans / X3D: [MSFS forum test](https://forums.flightsimulator.com/t/9800x3d-versus-9950x3d-for-msfs-2024/711781?page=3), [Hardware Busters](https://hwbusters.com/cpu/amd-ryzen-9-7950x3d-core-parking-problem-solution/), [TechFuel](https://techfuelhq.com/gaming/ultimate-performance-power-plan-2026/), [TechPowerUp](https://techpowerup.com/review/amd-ryzen-7-7800x3d/28.html)
- VBS / anti-cheat: [Tom's Hardware](https://www.tomshardware.com/news/windows-vbs-harms-performance-rtx-4090), [Tom's Hardware benchmarks](https://www.tomshardware.com/news/windows-11-gaming-benchmarks-performance-vbs-hvci-security/2), [HotHardware](https://hothardware.com/news/default-windows-setting-choke-game-performance-on-flagship-gpus), [Riot: Vanguard On-Demand](https://www.riotgames.com/en/news/vanguard-on-demand), [FACEIT requirements FAQ](https://support.faceit.com/hc/en-us/articles/23117181142556-Windows-Security-Requirements-FAQ)
- Network/MMCSS: [Blur Busters forum](https://forums.blurbusters.com/viewtopic.php?p=118002), [SpeedGuide](https://www.speedguide.net/articles/-5812/p-0)
- Windowed games: [Microsoft Support](https://support.microsoft.com/en-us/topic/3f006843-2c7e-4ed0-9a5e-f9389e535952), [ElevenForum registry guide](https://www.elevenforum.com/t/turn-on-or-off-optimizations-for-windowed-games-in-windows-11.4943/)
- HAGS: [rk.edu.pl WoW test](https://rk.edu.pl/en/testing-hardware-accelerated-gpu-scheduling-world-warcraft/), [DEV Community](https://dev.to/irender_gpu_cloud/is-hardware-accelerated-gpu-scheduling-still-worth-it-in-2025-3mel)
- SysMain: [ElevenForum](https://www.elevenforum.com/t/does-disabling-sysmain-superfetch-make-any-sense-with-an-nvme-system-drive.6625)
- Input lag: [frozentweaks latency chain](https://frozentweaks.com/guides/reduce-input-lag), [Respawno frame generation](https://respawno.com/hardware-blogs/frame-generation-input-lag), [rottenwifi](https://rottenwifi.com/how-to-reduce-input-lag-for-pc-gaming/)
- RAM speed / channels: [TechSpot stock vs EXPO](https://www.techspot.com/news/103975-cheap-vs-premium-ddr5-stock-vs-expoxmp-memory.html), [TechPowerUp Zen 5 scaling](https://techpowerup.com/review/ddr5-memory-performance-scaling-with-amd-zen-5/22.html), [PC Gamer single channel](https://www.pcgamer.com/hardware/memory/single-channel-dram-is-bad-news-for-pc-gaming-but-depending-on-what-cpu-you-have-its-not-actually-as-awful-as-you-might-think/), [How-To Geek on half-speed readings](https://www.howtogeek.com/801842/why-is-my-ram-reporting-half-its-speed/), [Microsoft Win32_PhysicalMemory](https://learn.microsoft.com/windows/win32/cimwin32prov/win32-physicalmemory)
- Monitor on motherboard: [Tom's Hardware forum](https://forums.tomshardware.com/threads/why-do-i-get-pow-game-fps-when-my-monitor-is-plugged-directly-into-the-motherboard.2634034), [AWD-IT](https://www.awd-it.co.uk/gaming-news/Where-Do-I-Plug-My-Monitor-Into-a-Gaming-PC.html)
- Visual effects / background apps: [SevenForums](https://www.sevenforums.com/tutorials/1908-visual-effects-settings-change-post473631.html), [MSFN](https://msfn.org/board/topic/41008-visual-effects-performance-in-registry), [ElevenForum background apps](https://elevenforum.com/t/enable-or-disable-background-apps-in-windows-11.923/)
- Timer precision (0.5 vs 0.507 ms is per-system, not adopted): [amitxv/TimerResolution](https://github.com/amitxv/TimerResolution), [Blur Busters thread](https://forums.blurbusters.com/viewtopic.php?p=108225)
- Game Mode / 25H2 regression: [WhySoGeek](https://whysogeek.com/fix-windows-11-25h2-gaming-stutter-2026/), [windowsnews.ai](https://windowsnews.ai/article/windows-11-gaming-benchmarks-confirm-near-identical-average-fps-but-deep-minimum-frame-drops-raise-c.378605)
