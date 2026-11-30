# Best Shot Picker: Product and Technical Design Doc

**Version:** 1.6 · **Date:** November 29, 2026 · **Platform:** iOS 26+ (iPhone 17 Pro), SwiftUI
**Status:** Ready for implementation

> **Before you start:** The model and framework research in this doc comes from the author's knowledge, not a live web survey. Check items marked **⚠️ Verify** against current Apple docs and Hugging Face before you build. The core design uses stable Apple frameworks (PhotoKit, Vision, Core Image, Accelerate), so the risk is low.

---

## 0. Changelog and decisions

### v1.6 changes
| # | Decision | Effect on the design |
|---|---|---|
| D12 | **Deduplicate bursts too, including hidden burst frames.** | Every lookup by ID uses `includeAllBurstAssets` (§7.8, §7.11). Without it PhotoKit only returns a burst's representative frame, which broke thumbnails ("Tap to retry"), made Confirm delete nothing without a prompt, and dropped hidden frames from skip/kept memory so the batch came back. Batches with burst frames get a "burst" subtitle and a short explanation (§4.2). Deletion fails loudly if no photo can be found. |

### v1.5 changes
| # | Decision | Effect on the design |
|---|---|---|
| D11 | **Swipe through photos in the main review screen; one keep selector per photo.** Replaces the separate "Set as best" and "Keep this too" buttons. | The big photo area becomes a swipeable pager over all photos, starting on the AI pick (§4.2). Each photo has a Photos-style selection circle in its top-right corner: empty = will be deleted, ✓ = will be kept. Only the AI pick starts selected. The viewer has a single selector in its bottom-right corner (§4.3). Left/right swipes never leave the review; only the Back button does. Supersedes the D6 controls (keeping several photos still works) and the "current best" override. |

### v1.4 changes
| # | Decision | Effect on the design |
|---|---|---|
| D9 | **"Delete all" button** between Skip and Confirm: deletes every photo in the batch, including the best. | Action bar becomes Skip · Delete all · Confirm (§4.2). Same single system prompt, dry run, cancel handling and Recently Deleted safety net as Confirm. Photos that can't be deleted stay and are remembered as kept (D8). Logged as `deletedAll`. |
| D10 | **Images never spin forever.** | If a photo can't be loaded (iCloud download fails, asset gone, timeout after 45 s), the view falls back to a small local version, then to a "Tap to retry" placeholder, and logs the PhotoKit error (§7.8). |

### v1.3 changes
| # | Decision | Effect on the design |
|---|---|---|
| D8 | **Photos kept on Confirm count as reviewed.** A batch made only of photos you already skipped or kept is hidden in later scans. | New kept-photo memory (`KeptAsset`) next to the skip memory; the scan's hide filter now uses "skipped ∪ kept" (§7.9). Me tab gets "Kept photos remembered" + "Clear kept photos" (§4.4). Resolves the v1.2 open issue where 2+ kept photos came back as a new batch. |

### v1.2 changes
| # | Decision | Effect on the design |
|---|---|---|
| D6 | *(Controls superseded by D11.)* **Keep more than one photo per batch.** Besides the best photo, you can mark any other photos "Keep this too". | New "Keep this too" control in the viewer and thumbnail long-press menu; green ✓ badge on extra keeps; Confirm deletes only photos that aren't kept (§4.2, §4.3, §7.11). Extra keeps don't change the AI pick or its reason. |
| D7 | Default similarity threshold **T = 0.5** (was a 0.35–0.5 guess) | Chosen from real use on an iPhone 17 Pro Max: 0.45 split one 7-photo scene into 4 + 3. Still tunable in Debug and the Calibration tool (§7.7). |

### v1.1 changes
| # | Decision | Effect on the design |
|---|---|---|
| D1 | Target devices: **iPhone 17 Pro** (both users) | Minimum iOS 26. Apple Intelligence is available, so **Foundation Models is the main reason generator**, with a template fallback. The on-device AI tie-breaker for close calls (v2) is realistic. |
| D2 | **One system delete prompt per batch** | The "delete all at the end" option is removed. Confirm deletes right away. |
| D3 | **Skipped batches aren't shown again.** The Me tab has a button to clear this memory. | New skip memory (§7.9) and Me tab "Review history" section (§4.4) |
| D4 | Shared Library photos: deleting them is fine, even though it affects other people | No special handling or warnings for shared items |
| D5 | **60 s** maximum gap between consecutive photos in a batch | Hard limit. The 5-minute rule is removed. |

---

## Part A: Product Design

### 1. Problem and goals

**Problem:** You take several shots of each scene so you can pick the best one later. Picking takes time or gets forgotten, so duplicates fill up iPhone and iCloud storage.

**Goals**
- G1: Automatically find groups ("batches") of near-duplicate photos of the same scene.
- G2: Automatically suggest the best photo in each batch, with a short reason you can read.
- G3: Make reviewing fast: about 3–5 seconds per batch, one tap to confirm.
- G4: Everything runs on the phone. No photos leave the device.
- G5: Review starts within seconds, while scanning continues in the background.

**Non-goals (v1)**
- Cloud AI processing
- Video or Live Photo motion analysis (Live Photos are treated as still photos)
- Editing, auto-enhancing or merging photos
- Accounts or payments (the Me tab is mostly a placeholder)

### 2. Users
- **Primary:** two users (husband and wife), both on iPhone 17 Pro with iOS 26+, using iCloud Photos.
- **Future:** App Store users with the same habit.

### 3. Information architecture

```
TabView
├── Home tab
│   ├── HomeView (start button + optional start date)
│   └── → ReviewFlowView (pushed full screen)
│        └── → PhotoViewer (full-screen modal)
└── Me tab
    └── MeView (Review history + clear skipped batches, About, hidden Debug)
```

### 4. Screens in detail

#### 4.1 Home tab

```
┌─────────────────────────────┐
│                             │
│   ┌───────────────────────┐ │
│   │ Start picking best    │ │   ← big primary button, centered
│   │ photos                │ │
│   └───────────────────────┘ │
│                             │
│   Only photos since  [  ◯ ] │   ← Toggle (off = all photos)
│   [ Nov 1, 2026        ▾ ]  │   ← compact DatePicker, shown when toggle is on
│                             │
│   Last run: Nov 27 · 12     │   ← optional small caption
│   batches · 340 MB freed    │
├─────────────────────────────┤
│   🏠 Home        👤 Me      │
└─────────────────────────────┘
```

**Behavior**
- The start date is optional. When it's set, the app only includes photos with `creationDate >= startOfDay(selectedDate)` in the local time zone ("on or after" includes the whole selected day).
- The toggle and date are saved with `@AppStorage`.
- The date picker's maximum is today.
- **Tapping the button:**
  1. Check photo access. If it hasn't been asked yet, ask for `.readWrite`. If access is **Limited**, show a notice that only the selected photos are visible, plus a "Change" action (`presentLimitedLibraryPicker`). If access is **Denied**, show an explanation and an "Open Settings" button.
  2. Push `ReviewFlowView` and start the scan pipeline.

#### 4.2 Review flow (main flow)

```
┌─────────────────────────────┐
│ ‹ Back   Sat, Nov 28 2026   │  ← title: date/time of FIRST photo in batch
│          3:42 PM            │
│          Batch 4 · 5 photos │  ← subtitle (small)
├─────────────────────────────┤
│ ┌──┐┏━━┓┌──┐┌──┐┌──┐        │  ← thumbnail strip, FIXED height (~110pt)
│ │ ◯││✨✓│ ◯││ ◯││ ✓│  →     │     small selector = kept or not; bold frame =
│ └──┘┗━━┛└──┘└──┘└──┘        │     photo on screen; ✨ = AI pick
│  1  [2]  3   4   5          │  ← 1-based index; tap → jump the pager there
├─────────────────────────────┤
│ ┌─────────────────────────┐ │
│ │2 / 5 ✨AI pick       (✓)│ │  ← selector circle, top-right: tap to toggle keep
│ │                         │ │
│ │   ‹ swipe ›  PHOTO 2    │ │  ← pager: swipe left/right through ALL photos
│ │                         │ │     tap → full-screen viewer
│ └─────────────────────────┘ │
│   ✨ AI pick: Photo 2        │
│   Everyone's eyes are open  │  ← reason (1–2 lines)
│   (blinks in 1 and 4).      │
├─────────────────────────────┤
│ [Skip][Delete all][Keep #2 &│  ← action bar (D9)
│                   #5, del 3]│
└─────────────────────────────┘
```

**Title bar**
- Shows the date and time of the first photo in the batch, in the local format (for example "Sat, Nov 28, 2026 · 3:42 PM").
- Subtitle: "Batch N · K photos", or "Batch N · scanning…" while scanning continues. There's no total, because the total isn't known until scanning finishes.

**Two kinds of controls (D11).** Per-photo choices (keep / don't keep) use a selection circle drawn *on* the photo, like selecting photos in the Photos app. Batch decisions (Skip, Delete all, Confirm) are regular buttons in the action bar at the bottom. The two never look alike.

**Thumbnail strip**
- Horizontal `ScrollView` with a fixed height (80×80pt thumbnail + index label ≈ 110pt). The layout never jumps.
- 1-based index below each thumbnail, in capture order.
- Each thumbnail shows a small, non-interactive selector circle in its bottom-right corner (✓ kept, ◯ not kept). Photos that will be deleted are dimmed.
- ✨ badge on the AI pick.
- A bold frame and bold index mark the photo currently shown in the pager.
- Tapping a thumbnail jumps the pager to that photo. Auto-scrolls to keep the on-screen photo visible.

**Photo pager (main area)**
- Swipe left/right to go to the next/previous photo in the batch. You can review every photo without opening the full-screen viewer.
- Opens on the AI pick.
- Each photo is aspect-fit, filling the remaining vertical space, with:
  - **Selector circle, top-right** (34pt, 54pt tap target): empty circle = will be deleted; filled accent circle with ✓ = will be kept. Tap to toggle.
  - A small label, top-left: "2 / 5", "✨ AI pick" on the AI's choice, ♥ on Favorites.
- Tapping the photo opens the full-screen viewer at the same photo.
- **Back navigation:** in the review screen, the left/right swipe is reserved for paging, so iOS's swipe-back gesture (edge and full-screen) is turned off. The only way out is the **‹ Back** button.
- If analysis isn't finished yet (rare, because the pipeline works ahead), show a shimmer and "Analyzing…".

**Reason text**
- Below the pager. One or two short sentences explaining the AI pick (§7.5, §7.6). It always describes the AI pick, whichever photo is on screen.
- If confidence is low, show a "Close call: photos 2 and 3 are very similar" label.

**Keep selection (D11, replaces the D6 controls)**
- When a batch opens, only the AI pick is selected. Every other photo starts unselected (will be deleted).
- Tap any photo's selector to keep or un-keep it. Any number of photos can be kept, including none.
- The AI pick can be un-selected like any other photo. There's no separate "best" choice anymore: the AI pick is just the default selection.
- The selection is per batch and resets for the next batch. It doesn't change the AI pick, the score or the reason text.
- Changes are logged locally (`ReviewRecord`) for tuning: `chosenID` is the AI pick if it was kept, otherwise the first kept photo.

**Action bar.** Three buttons, left to right: Skip · Delete all · Confirm. Each action moves to the next batch.
- **Skip** (secondary style): no change to the photo library. The batch is **remembered as skipped** and isn't shown in later runs (§7.9).
- **Delete all** (red bordered, middle, D9): deletes every photo in the batch, whatever is selected. For batches where none of the shots is worth keeping.
  - Same flow as Confirm: one iOS system prompt; cancelling it stays on the batch and records nothing; respects dry run; deleted photos go to Recently Deleted.
  - Photos that can't be deleted (synced from a computer) stay and are remembered as kept (D8). Disabled if no photo in the batch can be deleted.
  - Toast: "Deleted all 6 photos · Recover in Photos › Recently Deleted" (or "Dry run: would delete all 6 photos").
  - Logged as a `ReviewRecord` with action `deletedAll` and no chosen photo; it doesn't count toward AI agreement.
- **Confirm** (primary style): the label says what will happen. It deletes every photo in the batch that isn't selected.
  - Labels: "Keep #2, delete 4" · "Keep #2 & #5, delete 3" · "Keep #1, #3 & #5, delete 3" · "Keep 4 photos, delete 2" (4+ kept) · "Keep all" (nothing to delete).
  - If no photo is selected, Confirm is disabled and reads "Select photos to keep". Use **Delete all** to remove the whole batch.
  - If nothing would be deleted, Confirm doesn't show a system prompt. It just records the batch as confirmed and moves on, with the toast "Kept all N photos".
  - iOS **always** shows its own confirmation dialog, **once per batch** (decision D2). If you cancel it, stay on the same batch and record nothing.
  - Deleted photos go to **Recently Deleted** for about 30 days. iCloud Photos syncs the deletion to other devices and to Shared Library members (accepted, D4).
  - Haptic feedback, transition to the next batch, and a toast for about 3 seconds: "Deleted 4 photos · Recover in Photos › Recently Deleted".

**States**

| State | What you see |
|---|---|
| Scanning, no batch found yet | Spinner + "Looking for similar photos… (scanned 340 of 5,210)" |
| Batch ready | The review UI above |
| You're faster than the scanner | Spinner in place of the strip and best photo: "Finding the next batch…" + progress |
| Finished | Thumbnails and best photo are replaced by a summary: "All done! 🎉 Reviewed 12 batches · deleted 38 photos · ~410 MB freed · 5 previously skipped batches hidden" + "Back to Home" |
| No batches found | "No new similar photo groups since <date>." If some batches were hidden: "(5 previously skipped batches hidden; you can reset this in Me)" |
| Error loading one photo | Skip that photo silently and log it. If a whole batch fails, skip it automatically without recording it as skipped. |
| Thumbnail or best photo can't be displayed (D10) | Never an endless spinner: after a failure or 45 s, try a small local version; if that also fails, show "Tap to retry". The PhotoKit error is logged. |

**Leaving mid-flow.** Back stops the pipeline. The current batch is **not** recorded as skipped. Cached features make the next run fast.

#### 4.3 Full-screen photo viewer
- Black background, pinch or double-tap to zoom, swipe left/right between photos in the batch, swipe down to dismiss.
- Opens at the photo you tapped and shares the position with the main pager: closing the viewer leaves the pager on the photo you were last looking at.
- Top: "2 / 5", "✨ AI pick" on the AI's choice, and a close (✕) button.
- **Bottom-right: one selector circle** (40pt), the same control as in the main screen (D11). Tap to keep / un-keep the photo on screen. It stays in sync with the main screen.
- No other buttons.
- Optional: an info panel with signal scores ("Eyes open: 3/3 · Sharpness: high").
- Loads full resolution (iCloud download allowed). Shows the cached thumbnail while it loads.

#### 4.4 Me tab

```
┌─────────────────────────────┐
│  👤 Guest                    │
├─────────────────────────────┤
│  REVIEW HISTORY             │
│  Skipped batches remembered │
│                        23   │
│  [ Clear skipped batches ]  │  ← destructive-style button
│  Kept photos remembered     │
│                        41   │
│  [ Clear kept photos ]      │  ← destructive-style button (D8)
│  Batches you skipped, and   │
│  photos you kept, are hidden│
│  in later scans. Clear to   │
│  see them again.            │
├─────────────────────────────┤
│  ABOUT                      │
│  Privacy: all processing    │
│  happens on your device     │
│  Version 1.0 (1)            │  ← tap 7× → Debug section
└─────────────────────────────┘
```

**Clear skipped batches**
- Shows the current count of remembered skipped batches. The button is disabled when the count is 0.
- Tapping shows a `confirmationDialog`: "Clear 23 skipped batches? They'll appear again the next time you scan." with "Clear" (destructive) and "Cancel".
- Clearing only deletes the skip memory. **No photos are affected.**

**Clear kept photos (D8)**
- Shows how many photos are remembered as kept. Disabled at 0.
- Confirmation: "Forget 41 kept photos? Groups of them can appear again the next time you scan."
- Only deletes the kept memory. Like skip clearing, it takes effect on the next scan.
- If a review session is running in the Home tab, clearing takes effect on the **next** scan. The current session isn't changed.
- Toast afterwards: "Skipped batches cleared".

**Hidden Debug section** (tap the version 7×): similarity threshold, score weights, dry-run delete toggle, calibration tool (§9.3), reset feature cache.

### 5. Edge cases and product rules

| Case | Rule |
|---|---|
| Videos | Excluded |
| Screenshots | Excluded (`mediaSubtypes.photoScreenshot`) |
| Burst photos (D12) | Include all frames (`includeAllBurstAssets`), including the hidden ones that only show in the burst's "Select…" view. They take storage, so deleting them is the point. The same burst ID always means the same batch (max 30; longer bursts split). Subtitle says "· burst" and a caption explains the hidden frames. |
| Live Photos | Treated as stills. Deleting removes the whole Live Photo. |
| Swipe-back gesture in the review screen (D11) | Disabled; left/right swipes page through photos. Leave with the Back button. Re-enabled on other screens. |
| No photo selected | Confirm is disabled ("Select photos to keep"); Skip and Delete all still work |
| Favorite among the photos to be deleted | The Confirm area shows a warning line: "Photo 3 is a Favorite and will be deleted". A favorite also gets a small score boost. |
| Edited photos | Treated normally. Small score boost. |
| Shared Library photos | Treated like any other photo. Deletion is allowed (D4). |
| Photos that can't be deleted (for example, synced from a Mac via Finder) | `asset.canPerform(.delete) == false`: leave out of deletion and add a note: "1 photo can't be deleted (synced from computer)". |
| iCloud "Optimize Storage" | Allow network access. Show a download indicator. |
| Batch size | Minimum 2, maximum 30 (split longer ones). |
| Single photo, no similar neighbors | Never shown |
| Skipped batch | Hidden in future runs until cleared in Me (§7.9) |
| Kept photos (D8) | Hidden in future runs while every photo in the batch is already kept or skipped; cleared separately in Me |
| Confirmed batch | Doesn't come back. All photos left after Confirm (the best + extra keeps, plus any that couldn't be deleted) are remembered as kept (D8), so a batch of only those photos is hidden. If kept photos later form a batch with a photo you haven't reviewed, that batch is new and is shown. Dry-run confirms are remembered too. |
| Extra keep is a Favorite | No warning (it isn't deleted). The Favorite warning only lists photos that will actually be deleted. |
| Back during review or cancelled system prompt | Not recorded. The batch shows again next time. |

---

## Part B: Technical Design

### 6. Model research and recommendation

#### 6.1 The two ML jobs
1. **Similarity:** are two consecutive photos the same scene?
2. **Best-photo judgment:** rank photos in a batch by human-perceived quality (blinks, expressions, sharpness, exposure, composition).

#### 6.2 Similarity options

| Option | Pros | Cons | Verdict |
|---|---|---|---|
| **Vision `GenerateImageFeaturePrintRequest`** | Built in, nothing to download, Neural Engine, ~10–30 ms per image, made for near-duplicate detection | Generic. Threshold needs calibration. | ✅ **v1 default** |
| **Apple MobileCLIP / MobileCLIP2** (Core ML on Hugging Face) | Strong semantic embeddings. Text embeddings enable future scene labels or search. | ~50–150 MB. Can group different photos of a similar subject too loosely. | 🔁 Upgrade path |
| **DINOv2 / DINOv3** small variants | Excellent instance-level similarity | Manual Core ML conversion. ⚠️ Verify license for App Store use. | Optional experiment |
| Perceptual hash (dHash/pHash) | Almost free | Breaks with reframing or zoom | Debug or prefilter only |

**Recommendation:** Vision FeaturePrint **+ 60 s time gap + GPS distance**, behind an `ImageEmbedder` protocol so it can be swapped later.

#### 6.3 Best-photo judgment options

| Option | What it gives | Verdict |
|---|---|---|
| `DetectFaceCaptureQualityRequest` | Quality score (0–1) per face: blur, lighting, pose, occlusion | ✅ Core |
| `DetectFaceLandmarksRequest` | Eye and mouth contours: eye openness, smile, plus roll/yaw/pitch | ✅ Core |
| `CIDetector` (faces) | `leftEyeClosed`, `rightEyeClosed`, `hasSmile` | ✅ Cross-check |
| `CalculateImageAestheticsScoresRequest` | `overallScore` (−1…1), `isUtility` | ✅ Core for scenes without faces |
| `ClassifyImageRequest` | Scene labels | ✅ Picks scene weights |
| `DetectHorizonRequest` | Horizon tilt | ✅ Landscapes |
| `RecognizeAnimalsRequest` | Cat and dog detection | ✅ Pets |
| Laplacian variance, histogram (Accelerate/vImage) | Sharpness, exposure, clipping | ✅ Core |
| **Apple Foundation Models** (on-device ~3B LLM, iOS 26+) | Natural-language reasons from structured facts, via guided generation | ✅ **Main reason generator** (available on iPhone 17 Pro). Template fallback is required. ⚠️ Verify whether image input is available to third-party apps in the current iOS. v1 sends only text facts. |
| On-device VLMs (Apple FastVLM, Qwen-VL 2–4B, SmolVLM, Gemma 3n) via MLX Swift | Holistic "which is better and why" | 🟡 **v2 tie-breaker** for close calls. iPhone 17 Pro has enough memory for a 4-bit 2–4B model. Likely needs the `increased-memory-limit` entitlement. ⚠️ Verify the latest models. |
| Cloud vision LLMs | Best quality | ❌ Privacy and cost; out of scope |

**Why not use a VLM for everything:** it takes seconds per comparison, gets inconsistent on subtle details like half-closed eyes, needs a GB-scale download, and drains battery. Dedicated Vision detectors are faster and more reliable for these signals.

**Hybrid architecture**
1. **Signal layer** (Vision + Core Image + Accelerate): deterministic and explainable. **It decides the best photo.**
2. **Explanation layer:** Foundation Models turns the measured facts into a natural sentence. A template engine is the fallback.
3. **(v2) AI judge:** when the top two scores are within the close-call margin, ask an on-device VLM to compare the two images.

#### 6.4 Targets
- **Deployment target: iOS 26.0**, built with the latest Xcode.
- Devices: iPhone 17 Pro (A19 Pro, Apple Intelligence capable).
- Foundation Models may still be unavailable at runtime (Apple Intelligence turned off, model still downloading, unsupported language). Always check `SystemLanguageModel.default.availability` and fall back to the template.

---

### 7. System architecture

#### 7.1 Module overview

```
┌──────────────── UI (SwiftUI, @MainActor) ──────────────────┐
│ RootTabView · HomeView · ReviewFlowView · PhotoViewer · MeView│
│      ReviewViewModel (@Observable) · MeViewModel             │
└───────────────▲────────────────────────────┬───────────────┘
                │ AsyncStream<AnalyzedBatch>  │ confirm / skip
┌───────────────┴─────────────┐   ┌──────────▼──────────────┐
│ ScanPipeline (actor)        │   │ DeletionService          │
│  1 AssetSource (PhotoKit)   │   │ ReviewHistoryStore       │
│  2 FeatureExtractor         │   │  (skip memory, records)  │
│  3 BatchSegmenter           │   └──────────────────────────┘
│  4 SkipFilter  ◄────────────┼── ReviewHistoryStore
│  5 QualityAnalyzer          │   ┌──────────────────────────┐
│  6 BestPhotoRanker          │◄──┤ FeatureCache (SwiftData) │
│  7 ReasonGenerator          │   └──────────────────────────┘
└─────────────────────────────┘
        ▲ ImageLoader (PHCachingImageManager wrapper)
```

#### 7.2 Project structure

```
BestShot/
├── App/            BestShotApp.swift, RootTabView.swift
├── Features/
│   ├── Home/       HomeView.swift, HomeViewModel.swift
│   ├── Review/     ReviewFlowView.swift, ReviewViewModel.swift,
│   │               ThumbnailStrip.swift, BestPhotoCard.swift, ActionBar.swift,
│   │               DoneSummaryView.swift
│   ├── Viewer/     PhotoViewer.swift, ZoomableImage.swift
│   └── Me/         MeView.swift, MeViewModel.swift, DebugSettingsView.swift,
│                   CalibrationView.swift
├── Core/
│   ├── Photos/     PhotoLibraryService.swift, ImageLoader.swift, DeletionService.swift
│   ├── Pipeline/   ScanPipeline.swift, BatchSegmenter.swift, SkipFilter.swift
│   ├── Analysis/   FeatureExtractor.swift, ImageEmbedder.swift (protocol),
│   │               FaceAnalyzer.swift, FaceTracker.swift, ImageQualityAnalyzer.swift,
│   │               SceneClassifier.swift, BestPhotoRanker.swift
│   ├── Reasoning/  Reasoner.swift (protocol), TemplateReasoner.swift,
│   │               FoundationModelReasoner.swift
│   ├── Persistence/FeatureCache.swift, ReviewHistoryStore.swift, Models.swift
│   └── Config/     TuningConfig.swift
└── Tests/          Unit tests + fixture photo sets
```

#### 7.3 Data models

```swift
struct PhotoItem: Identifiable, Hashable, Sendable {
    let id: String                 // PHAsset.localIdentifier
    let creationDate: Date
    let location: CLLocation?
    let burstIdentifier: String?
    let isFavorite: Bool
    let hasAdjustments: Bool
    let pixelSize: CGSize
    let canDelete: Bool
}

struct FaceSignals: Sendable {
    let bbox: CGRect               // normalized
    let captureQuality: Float      // 0…1
    let leftEyeOpen: Float         // 0…1 (EAR, normalized per person in batch)
    let rightEyeOpen: Float
    let smile: Float               // 0…1
    let yaw: Float?, pitch: Float? // radians
    let faceSharpness: Float
}

struct QualitySignals: Sendable {
    let faces: [FaceSignals]
    let aesthetics: Float          // −1…1
    let isUtility: Bool
    let globalSharpness: Float
    let exposure: Float            // 0…1 (1 = ideal)
    let highlightClip: Float, shadowClip: Float
    let horizonTiltDeg: Float?
    let animalConfidence: Float?
    let sceneType: SceneType
}

enum SceneType: String, Sendable { case group, portrait, pet, landscape, food, document, general }

struct AnalyzedBatch: Identifiable, Sendable {
    let id: UUID
    let photos: [PhotoItem]        // capture order; display index = position + 1
    let signals: [String: QualitySignals]
    let scores: [String: Double]
    let bestID: String
    let runnerUpID: String?
    let confidence: Double         // (s1 − s2) / s1
    let reason: String
    let reasonFacts: [ReasonFact]  // structured facts used to build the reason
    let sceneType: SceneType
}
```

#### 7.4 Pipeline: streaming batches

```swift
actor ScanPipeline {
    func batches(since start: Date?) -> AsyncStream<AnalyzedBatch>
    func cancel()
    var progress: ScanProgress { get }   // scanned, total, hiddenSkipped
}
```

**Flow**
1. **Fetch**
   ```swift
   let opts = PHFetchOptions()
   opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
   var preds = [NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue),
                NSPredicate(format: "NOT ((mediaSubtypes & %d) != 0)",
                            PHAssetMediaSubtype.photoScreenshot.rawValue)]
   if let start { preds.append(NSPredicate(format: "creationDate >= %@", start as NSDate)) }
   opts.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: preds)
   opts.includeAllBurstAssets = true
   let result = PHAsset.fetchAssets(with: opts)   // lazy
   ```
2. **Walk forward in order.** Get each embedding from `FeatureCache`, or compute it at 384px.
3. **Segment as you go** (§7.7).
4. **When a batch closes:**
   - (a) Run `SkipFilter` (§7.9). If the batch was previously skipped, drop it, increment `hiddenSkipped`, and continue. **Do this before quality analysis to save compute.**
   - (b) Quality analysis → ranking → reason.
   - (c) `yield`.
5. **Backpressure:** stay at most **3 analyzed batches ahead** of the user. Hidden batches don't count.
6. **Concurrency:** a `TaskGroup` with up to 4 parallel extractions. Drop to 1 when `ProcessInfo.thermalState >= .serious`.
7. **Never stall.** Every per-photo step (iCloud download, Vision, embedding) has a 60 s timeout; a photo that times out is skipped and logged. The Foundation Models call has a hard 3 s timeout even if it ignores cancellation. If the stream ends without finishing, the UI shows the summary with a "Scanning stopped early" message instead of waiting forever.
8. **Session lifetime.** The scan belongs to the review session, which is created when you tap Start and stopped only when you navigate Back. Switching tabs or opening the viewer doesn't stop it.
9. **Foreground only in v1.** `isIdleTimerDisabled = true` during review. (v2: `BGProcessingTask` to pre-compute embeddings overnight while charging.)
10. **Prewarm Foundation Models** (`session.prewarm()`) when the review flow opens.

Target time to first batch: under 2 seconds.

#### 7.5 Best-photo scoring

**Step 1: signals per photo** (analysis image 1280–1536px on the long edge. Don't use the full 48 MP original.)
- Faces: `DetectFaceRectanglesRequest` → `DetectFaceLandmarksRequest` + `DetectFaceCaptureQualityRequest`, plus `CIDetector` (`CIDetectorEyeBlink`, `CIDetectorSmile`).
  - **Eye openness:** eye aspect ratio (height / width of the eye contour), normalized per person to that person's batch maximum. Count an eye as closed if it's < 40% of that max, **or** if CIDetector says closed.
  - **Smile:** mouth-corner lift and width ratio from landmarks, combined with CIDetector `hasSmile`.
  - **Facing camera:** penalize |yaw| > 25°.
  - **Face sharpness:** Laplacian variance on the face crop.
- Global: aesthetics `overallScore` and `isUtility`, Laplacian variance, luminance histogram (mean, % clipped), horizon tilt, scene labels, animal detection.

**Step 2: match faces across the batch** (`FaceTracker`). Greedy or Hungarian matching on normalized bounding-box IoU and center distance. This works because shots are seconds apart. It gives each person a track across photos, so you get "Mom blinked in photo 3" and can tell when someone is missing from a photo.

**Step 3: scene type**

| Scene | Rule |
|---|---|
| group | ≥ 2 faces, each > 0.5% of the image area |
| portrait | 1 face > 3% of the image area |
| pet | animal detected, no significant faces |
| document | `isUtility` or document/text labels |
| landscape | landscape labels and/or horizon detected |
| food | food labels |
| general | everything else |

**Step 4: weighted score.** Normalize each signal within the batch (min–max) to 0…1.

| Signal | group | portrait | pet | landscape | food / general | document |
|---|---|---|---|---|---|---|
| Eyes open (min over all people) | **0.30** | 0.25 | – | – | – | – |
| Expression / smile (avg) | 0.15 | 0.20 | – | – | – | – |
| Face quality (min over people) | 0.15 | 0.20 | – | – | – | – |
| Everyone present and facing camera | 0.10 | 0.05 | – | – | – | – |
| Global sharpness | 0.10 | 0.10 | 0.35 | 0.25 | 0.30 | **0.60** |
| Exposure | 0.05 | 0.05 | 0.15 | 0.20 | 0.20 | 0.20 |
| Aesthetics | 0.15 | 0.15 | 0.35 | 0.40 | 0.45 | 0.10 |
| Horizon level | – | – | – | 0.15 | 0.05 | 0.10 |
| Animal visibility/confidence | – | – | 0.15 | – | – | – |

**Hard penalties** (multiply the score):
- Each person with eyes closed → ×0.6 (minimum ×0.3).
- Severe blur (sharpness < 35% of the batch max) → ×0.5.
- Fewer people than the batch's usual count → ×0.7.

**Gentle preferences:**
- Favorite: +0.05
- Edited: +0.03
- Exact tie: prefer the later photo

**Confidence** = (s₁ − s₂) / s₁. If it's < 0.05, show "Close call".

All weights and thresholds live in `TuningConfig` (Codable, editable in Debug).

#### 7.6 Reason generation

**Facts extraction (deterministic).** Compare the best photo with the others. Pick the top 1–3 signals by normalized margin, plus the penalties the other photos got. Output a list of `ReasonFact`:

```swift
enum ReasonFact: Codable, Sendable {
    case eyesOpenAll(blinkPhotos: [Int])
    case bestSmiles
    case sharpest(blurryPhotos: [Int])
    case bestExposure(overexposed: [Int], underexposed: [Int])
    case levelHorizon
    case everyonePresent(missingIn: [Int])
    case bestAesthetics
    case closeCall(with: Int)
}
```

**Primary: `FoundationModelReasoner`** (iOS 26 Foundation Models)

```swift
import FoundationModels

@Generable struct PhotoReason {
    @Guide(description: "One friendly, factual sentence under 25 words explaining why this photo is best. Mention photo numbers when useful. Do not invent details.")
    let text: String
}

let session = LanguageModelSession(instructions: """
You explain why a photo was chosen as the best of a group of similar photos.
Use ONLY the provided facts. Be concise and warm. No emojis.
""")
let response = try await session.respond(
    to: "Scene: group photo, 5 shots. Best: photo 2. Facts: \(factsJSON)",
    generating: PhotoReason.self)
```

- Generated inside the pipeline before the batch is yielded (the pipeline is ahead, so there's no visible delay).
- Timeout 3 s. On timeout, an error or unavailability, use the template.
- Use a new session per batch (or reset it) so the context stays small.
- ⚠️ Verify the exact API names against the current FoundationModels docs.

**Fallback: `TemplateReasoner`**
- "Everyone's eyes are open (blinks in photos 1 and 4)."
- "Sharpest of the 5 shots; photo 3 is blurry."
- "Best exposure; photo 2 is overexposed."
- "Level horizon and best composition."
- Fallback: "Best overall quality."

Join the top 2 phrases, up to about 120 characters.

#### 7.7 Batch segmentation

```
params: maxGap = 60s (hard), simThreshold = T (calibrate), anchorFactor = 1.3,
        maxGeoMeters = 50, maxBatch = 30

current = [first photo]
for each next photo p (prev = last of current, anchor = first of current):
    if p.burstID != nil && p.burstID == prev.burstID && current.count < maxBatch:
        append; continue
    gap     = p.time − prev.time
    dPrev   = distance(p, prev)
    dAnchor = distance(p, anchor)          // prevents slow drift chaining
    geoOK   = (either has no GPS) || meters(p, prev) < maxGeoMeters
    same    = gap <= maxGap && geoOK && dPrev <= T && dAnchor <= anchorFactor * T
    if same && current.count < maxBatch: append
    else: close(current) [emit if count >= 2]; current = [p]
close(current) at end
```

- **Threshold T:** FeaturePrint distance scales depend on the request revision. Don't hard-code a value. Calibrate with the Debug tool (§9.3). Default **T = 0.5** (D7, picked from real use; 0.45 split a 7-photo scene). ⚠️ Still verify on your data with the Calibration tool.
- Embeddings are cached, so tuning on re-runs is instant.

#### 7.8 Image loading
- `PHCachingImageManager`, `isNetworkAccessAllowed = true`.
- Sizes:
  - 384px for embeddings
  - 1280–1536px for quality analysis
  - 240px for thumbnails
  - screen size for the best-photo card
  - `PHImageManagerMaximumSize` for the zoomed viewer
- Prefetch thumbnails and card images for the next batch during review.
- **Display loading never hangs (D10).** Every display request ends in an image or a visible failure:
  1. Request the target size with network access (opportunistic: a degraded preview shows first). The final callback is always handled, including `image == nil` with `PHImageErrorKey`, cancellation and `PHImageResultIsInCloudKey`.
  2. On failure or after 45 s: request a 240px version without network access (local derivative).
  3. If there's still no image: "Tap to retry" placeholder. Log the asset ID, the error and whether network was allowed.
  - Likely causes: iCloud-only originals ("Optimize iPhone Storage") with no usable network (cellular data off for Photos, Low Power Mode, throttling), or assets deleted on another device after the scan. (The first real-world case turned out to be hidden burst frames looked up without burst-aware options; see D12.)
- **Lookups by ID (D12):** every `PHAsset.fetchAssets(withLocalIdentifiers:)` call goes through `PhotoLibraryService.fetchResult(for:)`, which sets `includeAllBurstAssets = true` and `includeHiddenAssets = true`. With default options PhotoKit silently returns only the representative frame of a burst, so the hidden frames found by the scan would look like they don't exist (no image, no delete, purged from memory by housekeeping).
- Pass the correct `CGImagePropertyOrientation` to every Vision and CIDetector call. Wrong orientation is a common cause of missed faces.

#### 7.9 Skip and kept memory (decisions D3, D8)

**Goal:** a batch you skipped never shows up again, even if:
- the segmentation changes slightly (threshold tuning, algorithm updates), or
- some of its photos were deleted outside the app.

You can clear the memory from the Me tab.

**Storage (SwiftData)**

```swift
@Model final class SkippedBatch {
    @Attribute(.unique) var id: UUID
    var assetIDs: [String]          // all photos in the batch when skipped
    var firstPhotoDate: Date
    var skippedAt: Date
    var algoVersion: Int
    @Relationship(deleteRule: .cascade) var assets: [SkippedAsset]
}

@Model final class SkippedAsset {   // index for fast lookup
    @Attribute(.unique) var assetID: String
    var batch: SkippedBatch?
}
```

```swift
@Model final class KeptAsset {      // D8: photos left after Confirm
    @Attribute(.unique) var assetID: String
    var keptAt: Date
}
```

**Filter rule (`SkipFilter`)**

```
reviewed = SkippedAsset index ∪ KeptAsset
hide(batch B) ⇔ every asset in B is in reviewed
```

| Scenario | Result |
|---|---|
| Same batch again | Hidden ✅ |
| Some photos deleted in the Photos app (batch is now smaller, still ≥ 2) | Hidden ✅ |
| Two skipped batches merge after tuning | Hidden ✅ (no new photos) |
| A skipped batch picks up a photo that was never skipped (tuning changed boundaries) | **Shown**: something new to review |
| Confirmed batch with 2+ kept photos; they re-form a batch next scan (D8) | Hidden ✅ |
| Kept photo from a confirmed batch is grouped with skipped photos | Hidden ✅ (all already reviewed) |
| Kept photos grouped with a photo never reviewed | **Shown**: something new to review |

**Operations (`ReviewHistoryStore`, an actor on the SwiftData `ModelContainer`)**
- `recordSkip(batch)`: insert a `SkippedBatch` and its `SkippedAsset` rows. An asset that's already indexed gets reassigned to the new record.
- `isFullySkipped(assetIDs) -> Bool`: one fetch with `#Predicate { ids.contains($0.assetID) }`, then compare counts.
- `skippedBatchCount() -> Int`: for the Me tab.
- `recordKept(assetIDs)` (D8): on a successful Confirm, insert a `KeptAsset` for every photo left in the batch.
- `reviewedAssetIDs()`: skipped ∪ kept, loaded by the pipeline at scan start.
- `keptPhotoCount()`, `clearKept()`: for the Me tab.
- `clearSkipped()`: delete all `SkippedBatch` rows (cascades to `SkippedAsset`).
- The pipeline **loads a snapshot of the reviewed (skipped ∪ kept) asset IDs into a `Set<String>` when it starts**, for O(1) checks. Skips and keeps made during the current session are added to the snapshot too. That's why clearing in Me only affects the next scan.
- Housekeeping (lazy, at app launch): remove `SkippedAsset` and `KeptAsset` rows whose PHAsset no longer exists.

**What isn't recorded:**
- Back or leaving mid-batch
- Cancelling the system delete prompt
- Batches skipped automatically because of load errors

#### 7.10 Other persistence

```swift
@Model final class CachedFeature {
    @Attribute(.unique) var assetID: String
    var modificationDate: Date      // invalidate if the asset was edited
    var embedding: Data             // archived feature print
    var qualityJSON: Data?          // cached QualitySignals
    var algoVersion: Int
}

@Model final class ReviewRecord {   // analytics / tuning
    var date: Date
    var action: String              // "skipped" | "confirmed" | "deletedAll" (D9)
    var assetCount: Int
    var chosenID: String
    var aiChosenID: String
    var keptCount: Int              // photos kept (D6/D11); = assetCount for skipped
    var sceneType: String
    var bytesFreedEstimate: Int64
}
```

#### 7.11 Deletion

```swift
// KeepSelection (BestShotCore): keptIDs (starts as [aiBestID]); toDelete = photos not kept and canDelete.
func delete(_ ids: [String]) async throws -> Int {
    guard !ids.isEmpty else { return 0 }            // "Keep all": no system prompt
    let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
    try await PHPhotoLibrary.shared().performChanges {
        PHAssetChangeRequest.deleteAssets(assets)
    }
    return ids.count
}
```

- One system prompt per batch (D2). If you cancel, an error is thrown. Catch it, stay on the batch, and record nothing.
- Fetch the assets with burst-aware options (D12). If fewer are found than requested, log it. If **none** are found, throw an error instead of reporting success: iOS shows no prompt for an empty delete, so a silent "success" would hide the bug and record the batch as done.
- After a successful deletion: write a `ReviewRecord`, remove the `CachedFeature` rows for the deleted assets, and advance.
- **`DRY_RUN_DELETE`** build flag or Debug toggle: log instead of deleting (use it during development).
- **Storage freed:** adds up `PHAssetResource` sizes. The common approach reads the undocumented `fileSize` key. That's fine for personal use; replace it with an estimate before an App Store release.

#### 7.12 Permissions and privacy
- `NSPhotoLibraryUsageDescription`: "Best Shot analyzes your photos on-device to find similar shots and suggest the best one. Nothing leaves your iPhone."
- `PHPhotoLibrary.requestAuthorization(for: .readWrite)`. Handle `.limited`.
- No network use except iCloud photo downloads through PhotoKit. Foundation Models runs on the device.

#### 7.13 Performance budget (iPhone 17 Pro, estimates; check with Instruments)

| Step | Per unit | 5,000-photo library |
|---|---|---|
| Fetch metadata | — | < 1 s |
| Embedding (384px, Neural Engine, incl. decode) | ~10–30 ms per photo | ~1–2 min on the first run, then cached |
| Quality analysis (batched photos only) | ~80–200 ms per photo | Lazy, 3 batches ahead |
| Foundation Models reason | ~0.5–1.5 s per batch | Hidden by working ahead |

---

### 8. Main code sketches

**Feature print**

```swift
import Vision
func embedding(for cg: CGImage, orientation: CGImagePropertyOrientation) async throws -> FeaturePrintObservation {
    try await GenerateImageFeaturePrintRequest().perform(on: cg, orientation: orientation)
}
// let d = try a.distance(to: b)   // ⚠️ Verify exact method name in current SDK
```

**Blink and smile (Core Image)**

```swift
let detector = CIDetector(ofType: CIDetectorTypeFace, context: nil,
                          options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])!
let faces = detector.features(in: ciImage, options: [
    CIDetectorEyeBlink: true, CIDetectorSmile: true,
    CIDetectorImageOrientation: exifOrientation]) as? [CIFaceFeature] ?? []
```

**Aesthetics**

```swift
let obs = try await CalculateImageAestheticsScoresRequest().perform(on: cg)
// obs.overallScore (−1…1), obs.isUtility
```

**Sharpness:** vImage grayscale → 3×3 Laplacian `[0,1,0, 1,-4,1, 0,1,0]` → `vDSP` variance. Run on the whole image and on each face crop.

**ReviewViewModel**

```swift
@MainActor @Observable final class ReviewViewModel {
    enum Phase { case scanning(ScanProgress), reviewing(AnalyzedBatch),
                 waitingForMore(ScanProgress), done(Summary), error(String) }
    var phase: Phase = .scanning(.zero)
    var selection: KeepSelection?        // keptIDs, starts as [AI pick], reset per batch (D11)
    var pageIndex: Int                   // photo shown in the pager and viewer (D11)

    func start(since: Date?)
    func toggleKeep(_ id: String)    // selector circle (D11)
    func skip() async        // history.recordSkip + ReviewRecord → advance
    func confirm() async     // delete → on success record → advance; on cancel stay
}
```

**MeViewModel**

```swift
@MainActor @Observable final class MeViewModel {
    var skippedCount = 0
    func refresh() async { skippedCount = await history.skippedBatchCount() }
    func clearSkipped() async { await history.clearSkipped(); await refresh() }
}
```

---

### 9. Testing plan

#### 9.1 Running on your Mac and iPhone
- Xcode on the MacBook. A free Personal Team works, but on-device builds expire after **7 days**. A paid developer account ($99/yr) removes this and enables TestFlight (easiest way to install on your wife's iPhone).
- **Simulator:** UI work only (drag photos in to fill its library). Vision results and speed differ, and Foundation Models depends on the host Mac's Apple Intelligence support.
- **Device (iPhone 17 Pro):** accuracy, performance, Foundation Models, deletion.
- **Safety:** keep `DRY_RUN_DELETE` on until segmentation and picking look right. Recently Deleted is the safety net, but iCloud syncs deletions everywhere.

#### 9.2 Automated tests
- **Unit:**
  - segmentation (synthetic times and distances, 60 s boundary: a 60.0 s gap merges, 60.1 s splits, bursts, anchor drift, maxBatch split)
  - date filter (a photo at 00:00:00 on the start date is included)
  - scoring normalization and penalties
  - face tracking
  - template reasons
- **Bursts (D12):** a burst batch's hidden frames load, delete (one prompt) and stay remembered after relaunch housekeeping; a delete that finds no assets shows an error and records nothing.
- **Kept memory (D8):** a confirmed batch's kept photos re-forming a batch → hidden; kept + skipped mix → hidden; kept + a new photo → shown; clear kept → shown again.
- **Skip memory:**
  - skipped batch hidden on the next run
  - subset after deletions → hidden
  - merged skipped batches → hidden
  - batch with a new photo → shown
  - Back and cancelled delete → not recorded
  - clear → batches show again
  - a running session isn't affected by clearing
- **Reasoner:** Foundation Models unavailable or timing out → template is used.
- **Fixture sets:** group-with-blink, portrait smile vs neutral, blurry vs sharp, overexposed, tilted landscape, pet, document, burst, "two scenes 30 s apart" (must split), "same scene 70 s apart" (must split, per the 60 s rule).
- **Integration:** a mock `AssetSource` feeds the pipeline, then check the expected batches, picks and hidden counts.
- **Keep selection (D11):** default keeps only the AI pick; toggling adds/removes; the AI pick can be un-selected; nothing selected → Confirm disabled; chosenID; Confirm labels; undeletable photos aren't counted.
- **UI tests:** skip, confirm, delete all (incl. cancel and an undeletable photo), image load failure → retry placeholder, cancel the system prompt, swipe paging (no swipe-back), selector toggle in pager and viewer stays in sync, thumbnail tap jumps the pager, "Keep all" confirm without a prompt, done state, permission denied, Me tab clear flow.

#### 9.3 Calibration tool (Debug)
- Shows consecutive photo pairs with gap and distance. Tag them same/different, export CSV, and pick T by best F1.
- Per-batch signal breakdown explains each pick.
- AI agreement rate (confirmations where the AI pick was kept ÷ all confirmations).

#### 9.4 Success metrics
- Time to first batch < 3 s
- Median review time per batch < 5 s
- < 5% of batches wrongly merge different scenes
- AI pick agreement ≥ 80%
- Zero accidental deletions
- Zero skipped or confirmed batches showing again (until cleared)

---

### 10. Milestones

| # | Milestone | Done when |
|---|---|---|
| M1 | App shell: tabs, Home (button + date), Me layout | Runs on iPhone 17 Pro |
| M2 | PhotoKit: permissions, fetch with date filter, debug list | Correct count and order |
| M3 | Embeddings, segmentation (60 s), feature cache, calibration screen | Batches look right on your library |
| M4 | Review UI with streaming batches (temporary pick = sharpest), viewer, override | Full flow with no deletion |
| M5 | Skip memory + Me tab "Clear skipped batches" | Skipped batches hidden on re-run; clear works |
| M6 | Deletion (dry run → real), cancel handling, done summary, toasts | Deletes correctly |
| M7 | Full quality analysis: faces, blink, smile, aesthetics, exposure, horizon, scene weights | Picks look sensible on fixtures and real photos |
| M8 | Reasons: facts → Foundation Models with template fallback; close-call label | Reasons are accurate and natural |
| M9 | Polish: backpressure, thermal handling, prefetch, haptics, storage-freed estimate | Smooth on 10k+ libraries |
| v2 | VLM tie-breaker, background pre-compute, weight learning from overrides, Me tab accounts, App Store prep | — |

**Working with an AI coding assistant:** give it this doc plus one milestone at a time. Ask for unit tests with each one. Keep `ImageEmbedder`, `AssetSource`, `Reasoner`, `ReviewHistoryStore` and `TuningConfig` stable so later changes don't affect the UI.

---

### 11. Open questions
None blocking. Revisit after M7 with real-library results:
- Do the starting score weights match your taste? (Tune using the override log.)
- Is the 0.05 close-call margin about right?

