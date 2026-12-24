# OpenTune

A free, open-source Windows gaming tune-up tool. It's a single PowerShell script with a WPF window: nothing to install, nothing to compile, and every change it can make is listed as plain data at the top of `OpenTune.ps1`. Each tweak is backed by research; see [RESEARCH.md](RESEARCH.md).

## Run
Double-click **`OpenTune.exe`** and approve the admin prompt. You can also run the script directly with `OpenTune.cmd`.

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
- **Game Boost (one button):** turns Boost on or off by hand. Exit OpenTune and everything it changed is undone.
  - Clears Windows' standby memory cache only when RAM is actually tight: cache over 1 GB and free memory under 1 GB, at most once every 2 minutes.
  - Sets a 0.5 ms system timer for smoother frame pacing. On Windows 11, reboot once after the first boost so games can use it.
  - Switches to the Ultimate Performance power plan. It skips this on dual-CCD Ryzen X3D chips and on laptops running on battery.
- **Check PC (read-only):** scans for the problems that cost the most FPS:
  - monitor set below its maximum refresh rate
  - monitor plugged into the motherboard instead of the graphics card
  - RAM not running at its rated speed (EXPO/XMP off)
  - outdated GPU driver
  - Game Mode off, HAGS and Memory Integrity state
  - power saver plan, low disk space, pending restart, mouse acceleration
- **Tweaks:** 13 research-backed settings. Before any change, your current values are saved to `%ProgramData%\OpenTune\backup.json`. **Revert** puts back exactly what you had, and **Undo all** reverts everything OpenTune changed.
- **Debloat:** removes common preinstalled apps. Only installed ones are listed.
- **Tools:** restore point (it tells you if Windows skipped one), System Restore, temp-file cleanup, flush DNS, ping/jitter test.
- **Monitor:** live CPU, RAM, free memory and standby cache, GPU load, temperature and VRAM (via nvidia-smi on NVIDIA cards), timer resolution, Boost state.

## Safety
- The first tweak you apply triggers a restore point. Every changed value is also backed up individually.
- The backup file is treated as untrusted. Revert only restores the exact keys and services each tweak owns, so an edited `backup.json` can't be used to write arbitrary admin settings. Backups and settings are written atomically, so a crash can't leave a half-written file.
- Start with Windows runs the copy in `C:\Program Files\OpenTune` (admin-only), so another program can't swap the exe the logon task launches.
- If a button or timer hits an error, it's logged instead of crashing the app.
- Slow tasks run in the background, so the window never freezes.
- `OpenTune.ps1 -SelfTest` checks the tweak list and runs apply → backup → revert on a throwaway registry key. It then runs the health scan and opens every tab off-screen. It never touches your real settings.

## Add a tweak
```powershell
@{ Category = 'Input'; Name = 'My tweak'; Desc = 'What it does, the evidence, and any downside.'
   Reg = @(,@('HKCU:\Path', 'ValueName', <new value>, <Windows default or $null>)) }
```
Add a row to RESEARCH.md with sources, then run `-SelfTest`.

## Notes
- HKCU tweaks apply to the account that approved the admin prompt.
- No tool can promise FPS numbers. Measure the 1% lows with CapFrameX or PresentMon, with Boost on and off.

## License
MIT
