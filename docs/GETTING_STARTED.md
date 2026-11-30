# Getting Started: from GitHub to your iPhone

This guide assumes you've never built an iOS app before. It takes you from a fresh MacBook Air to Best Shot running on your iPhone 17 Pro Max. Plan on 1–2 hours the first time, most of it downloading Xcode.

**What you need**
- MacBook Air (2025) on the latest macOS (Xcode 26 needs macOS Sequoia 15.6 or later; macOS 26 Tahoe is best)
- iPhone 17 Pro Max on iOS 26 or later
- A USB-C cable (the one that came with the iPhone works)
- Your Apple ID (a free one is fine to start)
- About 40 GB of free disk space on the Mac (Xcode is big)

---

## Part 1: Set up the Mac (one time)

### 1.1 Install Xcode
1. Open the **App Store** on the Mac, search for **Xcode**, and click **Get**. It's several GB, so this takes a while.
2. Open Xcode once it's installed. When it asks which platforms to install, make sure **iOS** is checked (the simulator is optional). Let it finish installing components.
3. Accept the license if asked.
4. Open **Terminal** (press ⌘-Space, type "Terminal") and run:
   ```bash
   xcode-select -p
   ```
   It should print `/Applications/Xcode.app/Contents/Developer`. If not, run:
   ```bash
   sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
   ```

### 1.2 Add your Apple ID to Xcode
1. In Xcode: **Xcode menu → Settings… → Accounts**.
2. Click **+** at the bottom left → **Apple Account** → sign in.
3. You'll now see a team called **"Your Name (Personal Team)"**. That's all you need for testing on your own phone.

> **Free vs. paid Apple Developer account**
> - **Free (Personal Team):** works for this guide. The app stops opening after **7 days** and you just run it from Xcode again to renew it. You can't use TestFlight.
> - **Paid ($99/year, developer.apple.com/programs):** apps last a year, and you can use **TestFlight** to install on your wife's iPhone without a cable. Start free; upgrade later if you like the app.

### 1.3 Get the code onto the Mac
The Mac needs access to your GitHub repo. The simplest way for a private or public repo is the GitHub CLI:

```bash
# Install Homebrew (the macOS package manager) if you don't have it:
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
# Follow the "Next steps" it prints to add brew to your PATH, then:
brew install gh git
gh auth login          # choose GitHub.com → HTTPS → "Login with a web browser"
mkdir -p ~/code && cd ~/code
gh repo clone xuemao/best_shot
cd best_shot
```

(If you'd rather use SSH like on the Linux laptop, create a key with `ssh-keygen -t ed25519`, add `~/.ssh/id_ed25519.pub` at github.com → Settings → SSH and GPG keys, then `git clone git@github.com:xuemao/best_shot.git`.)

To get new code later:
```bash
cd ~/code/best_shot
git pull
```

---

## Part 2: Set up the iPhone (one time)

1. **Turn on Developer Mode.** It's hidden until a Mac has talked to the phone, so do step 2 first if you can't find it.
   - Plug the iPhone into the Mac with the cable.
   - On the iPhone, tap **Trust** when asked "Trust This Computer?" and enter your passcode.
   - On the iPhone: **Settings → Privacy & Security → Developer Mode** (near the bottom) → turn **on** → the phone restarts → after restart, tap **Turn On** and enter your passcode.
2. **(Recommended) Turn on Apple Intelligence** so the app writes natural-sounding reasons: **Settings → Apple Intelligence & Siri → Apple Intelligence: on**. It downloads a model the first time. Without it, the app still works and uses simple template sentences.

---

## Part 3: Build and run on your iPhone

### 3.1 Open the project
In Finder, open `~/code/best_shot` and double-click **`BestShot.xcodeproj`**. (Or in Terminal: `open BestShot.xcodeproj`.)

Xcode opens. On the left is the **Project navigator** (file list). Wait a few seconds for "Resolving packages" or "Indexing" in the top bar to finish.

### 3.2 Set up signing (needed once)
Apple requires every app on a device to be signed with your team.

1. In the Project navigator, click the blue **BestShot** project icon at the very top.
2. In the middle pane, under **TARGETS**, select **BestShot**.
3. Open the **Signing & Capabilities** tab.
4. Make sure **Automatically manage signing** is checked.
5. **Team:** choose **"Your Name (Personal Team)"**.
6. **Bundle Identifier:** it's `com.xuemao.bestshot`. If Xcode shows a red error like *"Failed to register bundle identifier"* or *"is not available"*, change it to something unique, such as `com.xuemao.bestshot.yourname`. Any reverse-domain string works.

The error messages under "Signing" should go away within a few seconds.

> Tip: if you'd rather not repeat this after every `git pull`, see "Making signing stick" at the end.

### 3.3 Pick your iPhone as the run destination
At the top center of the Xcode window there's a bar that says **BestShot › (some device)**. Click the device part and choose your **iPhone** (listed under "iOS Device"). The first time, Xcode may say *"Preparing iPhone…"* or *"Copying shared cache symbols"*. Keep the phone unlocked and wait (this can take 5–10 minutes once).

You can also run over Wi-Fi later: in **Window → Devices and Simulators**, select the phone and check **Connect via network**.

### 3.4 Build and run
Press **⌘R** (or the ▶︎ Play button at the top left).

- Xcode compiles. Progress shows in the top bar.
- The first time, the app may install but refuse to open, with a message about an **"Untrusted Developer"**. Fix it on the iPhone: **Settings → General → VPN & Device Management →** tap your Apple ID under "Developer App" → **Trust**. Then press ⌘R again.
- The app opens on your phone. 🎉

To stop the app, press **⌘.** (Command-period) or the ■ Stop button. The app stays on your home screen and you can open it without Xcode (for 7 days on a free account).

---

## Part 4: Use and test the app safely

### Safety first: dry run is ON
The app starts in **dry-run mode**. **Confirm** only *pretends* to delete: it shows "Dry run: would delete N photos" and leaves your library untouched. Every review screen shows a blue "Dry run" note while it's on.

Keep dry run on until the groups and picks look right to you.

### First run
1. Tap **Start picking best photos**.
2. iOS asks for photo access. Choose **Allow Full Access** (the app needs it to find and delete duplicates; "Limited" only shows the photos you pick).
3. Tip: turn on **Only photos since** and pick a date about a week ago for your first try. Scanning the whole library the first time takes a minute or two per few thousand photos; later runs are much faster because results are cached.
4. Review screen:
   - The **top strip** shows all photos in the group. ★ = AI pick, colored border = current choice.
   - **Tap** any photo to open it full screen. Swipe between photos, pinch to zoom, swipe down to close, and tap **Set as best** to override the AI.
   - **Long-press** a thumbnail → **Set as best** is a shortcut.
   - **Skip**: leave this group alone. It won't show up again (you can reset this in **Me**).
   - **Keep #N, delete M**: keep the chosen photo, delete the rest.

### Unlock the Debug settings
**Me** tab → tap **Version 1.0 (1)** seven times. A **Debug** section appears with:
- **Debug settings**: dry-run toggle, the similarity threshold, score weights, an "info panel" in the viewer that shows each photo's scores, Apple Intelligence status, cache reset.
- **Calibration tool**: shows consecutive pairs of your recent photos with their "distance". Tag a few dozen as *Same scene* or *Different*, then tap **Apply suggested threshold**. This tunes grouping to your photos. Do this once early on.

### Turning on real deletion
When you trust the picks: **Me → Debug settings → Dry-run delete: off**.

Now **Keep #N, delete M** shows the iOS system prompt *"Allow Best Shot to delete N photos?"*. Tap **Delete** to confirm or **Don't Allow** to cancel (you stay on the same group).

Deleted photos go to **Photos → Albums → Recently Deleted** for about 30 days, and with iCloud Photos the deletion syncs to all your devices.

---

## Part 5: Everyday workflow (Linux → GitHub → Mac → iPhone)

1. Code changes are made on the Ubuntu laptop and pushed to GitHub.
2. On the Mac:
   ```bash
   cd ~/code/best_shot
   git pull
   ```
3. If Xcode is open, it reloads automatically. Press **⌘R** with the iPhone selected.
4. If the project files changed (new files added), Xcode might ask to "Revert" or "Keep Xcode Version". Choose **Revert** (use the version from disk).

**Free account reminder:** if the app stops opening after a week, plug in the phone and press ⌘R again.

---

## Part 6: If something goes wrong

### If the build fails
The app code was written on Linux, where the iOS SDK isn't available, so this is its first real compile. A few small errors on the first build are likely.
1. Open the **Issue navigator**: ⌘5 (the ⚠️ triangle icon in the left sidebar).
2. Click each red error to jump to the line.
3. Easiest fix: copy the error text (right-click → Copy) along with the file name, and send it back to me. I'll fix it and push; then `git pull` and ⌘R.

To copy the whole build log: **⌘9** (Report navigator) → select the latest **Build** → right-click → **Copy** or **Export**.

### Common problems
| Problem | Fix |
|---|---|
| "Signing for BestShot requires a development team" | Part 3.2: choose your Personal Team. |
| "Failed to register bundle identifier" | Change the Bundle Identifier to something unique. |
| iPhone isn't in the device list | Unlock the phone, re-plug the cable, tap **Trust**, check Developer Mode is on. **Window → Devices and Simulators** shows connection status. |
| "Developer Mode disabled" | Part 2, step 1. |
| "Untrusted Developer" when opening the app | iPhone **Settings → General → VPN & Device Management → Trust**. |
| "The maximum number of apps for free development profiles has been reached" | A free account allows 3 sideloaded apps at a time. Delete another dev app from the phone. |
| App opens then closes after a week | Free accounts expire after 7 days. Run from Xcode again. |
| "Package resolution failed" / `BestShotCore` missing | **File → Packages → Reset Package Caches**, then ⌘B. |
| Weird stale build errors | **Product → Clean Build Folder** (⇧⌘K), then ⌘R. |
| Reasons look like plain templates | Apple Intelligence is off or still downloading. Check **Me → Debug settings → Apple Intelligence**. |

### Seeing the app's logs
While the app runs from Xcode, the **debug console** at the bottom of the Xcode window (⇧⌘Y to show/hide) prints messages like `[DRY RUN] Would delete 3 photos` and any analysis errors. Copy these when reporting a problem.

---

## Optional

### Run the unit tests on the Mac
In Xcode: **⌘U** runs the `BestShotCore` tests (segmentation, scoring, reasons, skip memory). Or in Terminal:
```bash
cd ~/code/best_shot/BestShotCore && swift test
```

### Try it in the Simulator
Pick an **iPhone 17 Pro** simulator as the destination and press ⌘R. Drag photos from Finder onto the simulator window to add them to its Photos library. Vision results and speed differ from a real phone, so use the simulator for UI checks only.

### Signing and the project file
Your Team ID (`S2ZM6L4D6G`) is set in `project.yml`, so `BestShot.xcodeproj` already has it and you don't need to pick a team in Xcode. The project file is also normalized to Xcode's own format, so building shouldn't change any tracked file.

If `git status` ever shows `BestShot.xcodeproj` as modified after you build, Xcode rewrote it because a setting in the UI differed from the file. Don't commit it. Discard it with:
```bash
git checkout -- BestShot.xcodeproj
```
and ask for the setting to be added to `project.yml` instead. `project.yml` is the source of truth; the `.xcodeproj` is generated from it.

To regenerate the project yourself after editing `project.yml`:
```bash
brew install xcodegen
cd ~/code/best_shot && scripts/generate_project.sh
```
Use the script rather than plain `xcodegen generate`: it also rewrites the output into the exact format Xcode saves, so building doesn't leave the project modified.

### Installing on your wife's iPhone
- **Free account:** plug her phone into the Mac, enable Developer Mode on it (Part 2), select it as the destination, and press ⌘R. Same 7-day limit.
- **Paid account:** use TestFlight. **Product → Archive → Distribute App → TestFlight**, then invite her in App Store Connect. She installs the **TestFlight** app and gets updates over the air.
