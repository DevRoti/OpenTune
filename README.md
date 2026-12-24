# OpenTune

A free, open-source Windows gaming tune-up tool for desktops and laptops. It's a single PowerShell script with a WPF window: nothing to install, nothing to compile, and every change it can make is listed as plain data at the top of `OpenTune.ps1`. Each tweak is backed by research; see [RESEARCH.md](RESEARCH.md).

## What it runs on
- **Windows 10 (version 1809 or newer) or Windows 11**, on a desktop or a laptop, in any language, with NVIDIA, AMD or Intel graphics.
- **It adapts to the PC.** Laptops use the "Best performance" power mode instead of a desktop power plan, and only while plugged in. Tweaks that don't suit the PC are hidden.
- **It won't run** on Windows in S mode, or where scripts are blocked (common on work and school PCs). OpenTune tells you if it was blocked.
- **Tested on:** one Windows 11 desktop (AMD CPU, NVIDIA card). Laptop, Windows 10 and non-English behaviour is covered by simulated tests, not real machines yet.

## Run
Download **`OpenTune.exe`** from [Releases](https://github.com/DevRoti/OpenTune/releases/latest), double-click it and approve the admin prompt. You can also run the script directly with `OpenTune.cmd`.

To get it in your Start menu: **Tools → Install**. Tick **Start with Windows** on the Boost tab and OpenTune will sit in the tray. Auto Boost then works without you ever opening the app.

## Build the exe yourself
```
powershell -ExecutionPolicy Bypass -File build.ps1
```
This uses the C# compiler built into Windows, with no downloads. It runs the self-test first and refuses to build if anything fails.
- `OpenTune.exe` is a tiny launcher ([Launcher.cs](Launcher.cs)). It embeds `OpenTune.ps1` unchanged, so the exe does exactly what the script you can read does.
- It writes the script into an admin-only folder before running it, so no other program can swap it in between.
- Unsigned exes can trigger SmartScreen ("Windows protected your PC" → More info → Run anyway) or antivirus false positives. That's why the build prints a SHA256 hash you can publish.

## What it does
- **Auto Boost:** watches for 16 popular games (Valorant, CS2, Fortnite, Apex, Marvel Rivals, R6, Roblox, LoL, Overwatch, CoD, GTA V, Rocket League, Dota 2, PUBG) plus any you add. It turns Boost on when a game opens and off when it closes, and shows a tray notification each time.
- **Tray:** closing the window keeps OpenTune running in the tray. To quit, right-click the tray icon → Exit. Opening OpenTune a second time just brings up the running copy.
- **Game Boost (one button):** turns Boost on or off by hand. Turn it off or exit OpenTune, and your power setting and timer go back to how they were.
  - Clears Windows' standby memory cache only when RAM is actually tight: cache over 1 GB and free memory under 1 GB, at most once every 2 minutes.
  - Sets a 0.5 ms system timer for smoother frame pacing. On Windows 11 desktops, the first Boost also turns on the "global timer" tweak so games can use it. Reboot once. That tweak stays on until you revert it. On laptops it's left for you to choose, because it can use more battery.
  - Desktops switch to the Ultimate Performance power plan. Laptops switch to the "Best performance" power mode, and only when plugged in. Dual-CCD Ryzen X3D chips are left alone.
  - Your own power setting is saved to disk first. If the PC crashes or shuts down mid-game, OpenTune puts it back the next time it runs.
- **Check PC (read-only):** scans for the problems that cost the most FPS:
  - laptop running on battery
  - monitor set below its maximum refresh rate
  - monitor plugged into the motherboard instead of the graphics card
  - RAM not running at its rated speed (EXPO/XMP off)
  - outdated or missing GPU driver
  - Game Mode off, HAGS and Memory Integrity state
  - power saver plan, low disk space, pending restart, mouse acceleration
- **Background apps:** shows which apps are using your CPU. Tick the ones Boost should close every time it starts.
  - Nothing is closed unless you tick it. Windows parts, drivers, anti-cheat, games and their launchers can't be ticked.
  - Apps with a window are asked to close normally, so they can still offer to save. If one is still open after 5 seconds, it's left alone. Apps that only run hidden are stopped straight away.
  - Closed apps don't reopen when Boost ends.
- **Tweaks:** 13 research-backed settings. Before any change, your current values are saved to `%ProgramData%\OpenTune\backup.json`. **Revert** puts back exactly what you had, and **Undo all** reverts everything OpenTune changed.
- **Debloat:** removes common preinstalled apps. Only installed ones are listed.
- **Tools:** restore point (it tells you if Windows skipped one), System Restore, temp-file cleanup, flush DNS, ping/jitter test.
- **Monitor:** live CPU, RAM, free memory and standby cache, GPU load, temperature and VRAM (via nvidia-smi on NVIDIA cards), timer resolution, power source, Boost state. It only reads while you're looking at it.

## Safety
- The first tweak you apply triggers a restore point. Every changed value is also backed up individually.
- The backup file is treated as untrusted. Revert only restores the exact keys and services each tweak owns, so an edited `backup.json` can't be used to write arbitrary admin settings. Backups and settings are written atomically, so a crash can't leave a half-written file.
- Start with Windows runs the copy in `C:\Program Files\OpenTune` (admin-only), so another program can't swap the exe the logon task launches.
- If a button or timer hits an error, it's logged instead of crashing the app.
- Slow tasks run in the background, so the window never freezes.
- `OpenTune.ps1 -SelfTest` checks the tweak list and runs apply → backup → revert on a throwaway registry key. It plays through Boost on a pretend desktop and a pretend laptop, and closes a few throwaway test programs. It then runs the health scan and opens every tab off-screen. It never touches your real settings.

## Add a tweak
```powershell
@{ Category = 'Input'; Name = 'My tweak'; Desc = 'What it does, the evidence, and any downside.'
   Reg = @(,@('HKCU:\Path', 'ValueName', <new value>, <Windows default or $null>)) }
```
Add `DesktopOnly = $true` or `MinBuild = 22000` (Windows 11) if it doesn't suit every PC. Add a row to RESEARCH.md with sources, then run `-SelfTest`.

## Notes
- HKCU tweaks apply to the account that approved the admin prompt.
- No tool can promise FPS numbers. Measure the 1% lows with CapFrameX or PresentMon, with Boost on and off.

## License
MIT
