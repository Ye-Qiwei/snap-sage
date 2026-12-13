# Snap Sage

English · [中文](README.zh-CN.md)

Snap Sage is an iPhone camera app that helps you frame the shot while you are still holding the phone up. Point the camera, hold still for a moment, and it tells you the one thing worth changing: "take half a step left so the pole stops growing out of their head", "lower the phone to waist height". When the picture is ready, a green frame tells you to shoot. It works for the photos people actually take: friends, trips, food, pets.

<p align="center">
  <img src="docs/media/demo.gif" width="300" alt="Mock animation: framing, one suggestion, adjusting, green frame, shooting and saving the evaluation">
</p>
<p align="center"><sub>Mock animation with an illustrated scene, not camera footage. <a href="docs/media/demo.mp4">MP4</a></sub></p>

## What it does

Phone photos rarely disappoint because of the big things. They disappoint because of small things you only notice afterwards: a tilted horizon, feet cut off at the ankles, a lamppost right behind someone's head, a face half in shadow. Composition guides cover all of this, but nobody can recall a hundred rules while holding a phone up with someone waiting.

Snap Sage is like having an experienced photographer standing behind you:

- **Help while it can still make a difference.** Advice comes before you press the shutter, not when you look back at the photo, and it is always something you can do right away: step aside, crouch, zoom, or ask your subject to turn.
- **You know when you are done.** You don't have to keep adjusting. When the frame is good enough, it says so, and you can take the shot without missing the moment.
- **You learn as you shoot.** Every tip says why, so over time you start spotting these things yourself.
- **You can look back later.** Each photo keeps the score and advice from the moment it was taken, so you can see what worked and what could be better.

## How it works

The work is split in two. The phone does everything that has to happen instantly: it looks at every frame, works out what you are shooting and runs quick checks. Whether a picture actually looks good takes more than fixed rules, so once you hold the phone still, a single frame goes to a large language model that can see images (Claude or DeepSeek, your choice). The model scores it and picks one change. The numbered steps below match the numbers in the diagram.

```mermaid
flowchart TD
  subgraph phone["On the phone, every frame"]
    cam["① Camera and<br/>motion sensors"] --> ana["② On-device<br/>analysis"]
    ana --> scene["③ Scene<br/>detection"]
    ana --> checks["④ Quick checks<br/>(23 rules)"]
  end
  subgraph cloud["In the cloud, once per framing"]
    ask["⑤ Ask the<br/>model"] --> judge["⑥ Model<br/>judges"]
  end
  ana -- "held still 1 s,<br/>new framing" --> ask
  scene -- "rule cards" --> ask
  checks -. "signals" .-> ask
  judge --> done{"⑦ Good<br/>enough?"}
  done -- "no" --> tip["⑧ One<br/>suggestion"]
  done -- "yes" --> green["⑧ Green<br/>frame"]
  checks -- "cloud<br/>unavailable" --> tip
  tip -. "you adjust" .-> cam
  green --> shot["⑨ Shutter"]
```

**① Camera and motion sensors.** The back camera (0.5×, 1×, 2×) or the front camera sends about 12 frames a second for analysis. The motion sensors report how far the phone is tilted, whether it points up or down, and whether you are holding it still.

**② On-device analysis.** Apple's Vision framework, which runs on the phone, finds faces, 19 body joints, cats and dogs, and labels the scene ("food", "building", "beach" and so on). The app also measures overall brightness, blown-out highlights and crushed shadows, and compares the two halves of each face. Nothing leaves the phone at this step.

**③ Scene detection.** A portrait and a plate of food follow different rules, so the app first works out what you are shooting: portrait (including groups and selfies), people in a view, landscape, architecture and street, food and still life, or pets. It scores each scene from how big the people are, whether there is an animal, Vision's labels, and whether the camera points down at a table. A new scene has to win for a full second before it takes over, so the result doesn't flicker. If it guesses wrong, one tap switches it.

**④ Quick checks.** 23 hand-written rules catch clear-cut mistakes instantly: a tilted horizon, cut-off heads or feet, a backlit subject, a half-lit face, over- or underexposure, buildings that lean when you tilt up, a camera held too high for a pet, faces stretched at the edge of the ultra-wide lens. While the cloud model is available, their results are not shown on screen. They go to the model as signals instead (the dashed line from ④ to ⑤). Step ⑧ covers when they appear on screen.

**⑤ Ask the model.** Once the phone has been still for 1 second, the app sends the current frame, shrunk to a JPEG no larger than 1024 px on the long edge, together with:

- the **rule cards** for the detected scene. These are short composition rules compiled from Chinese, Japanese and English photography guides (248 in all, 89 for portraits). Each says when it applies, what to do and why. With an evaluation method, they form the model's instructions. They change only when the scene changes, so both providers cache them and sending them again costs almost nothing. Format: [docs/rule-cards.md](docs/rule-cards.md).
- the **signals** from ② and ④ (tilt angle, face positions, exposure and so on). They help the model tell a real problem from a deliberate effect such as a silhouette.
- the **previous two rounds** of scores and advice for this framing.

Each framing is sent only once. A new request goes out when the framing changes noticeably (compared on a coarse 6×8 brightness grid), or when the scene, zoom or camera changes. Requests are always at least 2 seconds apart.

**⑥ Model judges.** The model first gives an overall impression and a score from 1 to 10. It then rates seven aspects from 1 to 5: subject, placement and balance, edges and cropping, background, light, lines and perspective, and depth. Finally it picks the single change that would improve the picture most and can be done right now. You can use Claude (Haiku 5.5 by default, or Sonnet 5.5 and others) or DeepSeek Flash, and the model list updates itself from both providers. In compare mode, two models judge the same frame side by side.

**⑦ Good enough?** Left alone, a model can always find one more thing to fix, and you would never know when to stop. The frame counts as ready when any of these holds:

- the model itself says the picture is good;
- the score reaches your target (7 out of 10 by default) and no clear mistake is left;
- the score did not rise from the previous round, it is within one point of the target, and no clear mistake is left;
- you have already made four rounds of changes to this framing and the score reaches the target.

The previous rounds sent in ⑤ are what make this work. The model is told not to reopen problems that are already fixed and not to reverse its last advice. Rounds start over after a 30-second pause or a change of scene.

**⑧ One suggestion, or a green frame.** You see either one suggestion (what to do, why, and how far you are from the target, such as "6 now · 7 is good to shoot") or a green frame that says the picture is ready. There is only one thing on screen at a time and nothing to tap, so both hands stay on the phone. While the cloud is available, only the model speaks and the quick checks from ④ stay silent, so the two never contradict each other. When you are offline, have no API key, are over the monthly budget, or the request fails, the quick checks give the advice instead and the status bar says so. That is the line from ④ straight to ⑧. You adjust, and the loop starts again from ①.

**⑨ Shutter.** You can shoot at any time, not only at the green frame. When you do, the latest evaluation (score, verdict, suggestion and the seven ratings) is written into the photo's description fields (EXIF and IPTC), so it travels with the file. A copy goes into the in-app shot log, together with the frame the model actually saw.

## Install

You need a Mac with **Xcode 26 or later** and an iPhone on **iOS 17 or later**. It was developed and tested on an iPhone 15 Plus. The Xcode project is called ComposeCoach. On the home screen the app appears as 构图助手.

1. Clone the repository:
   ```sh
   git clone https://github.com/Ye-Qiwei/snap-sage.git
   ```
2. Copy the signing settings and fill in your own bundle ID and Team ID:
   ```sh
   cp Config/Local.xcconfig.example Config/Local.xcconfig
   ```
   `Config/Local.xcconfig` is git-ignored. You can also leave it empty and pick a team under Signing & Capabilities in Xcode.
3. Open `ComposeCoach.xcodeproj` in Xcode.
4. Connect the iPhone and turn on Developer Mode (Settings → Privacy & Security → Developer Mode). Select the phone as the run destination and click Run.
5. On first launch, trust your developer certificate in Settings → General → VPN & Device Management.

With a free Apple ID the installed app expires after 7 days. Run it from Xcode again to renew it. With the Apple Developer Program it lasts a year.

You can try most of the logic without a phone. In the Simulator, Settings → "Check rules on a photo" runs the same rules on a photo from the library and can ask the cloud model about it.

## Configure

Everything is in the app under **Settings → Models and usage**.

| Setting | Notes |
| --- | --- |
| API key | Get one from [Claude Platform](https://platform.claude.com/) or [DeepSeek Platform](https://platform.deepseek.com/api_keys). Paste it, tap Save, then Test connection. It is stored only in the iPhone's keychain. |
| Model | Grouped by provider. Only models that accept images are listed. The list refreshes weekly from the providers' model APIs, or when you ask. |
| Compare mode | Pick a second model. Both judge the same frame side by side, and both opinions go into the shot log. Both are charged. |
| Good-to-shoot score | 5 to 9, default 7. |
| Monthly cap | Default US$5. Above it the app switches to the quick checks. The page also shows this month's calls, cost and average latency for each provider. |

Other settings: interface language (Chinese, Japanese, English), rule-of-thirds grid, debug overlay for detections, shot log, and clearing the usage history.

## Cost

These are list prices as of December 2026, per million tokens. Claude Haiku 5.5 costs US$0.10 for input and US$0.50 for output. DeepSeek Flash costs US$0.15 to 0.30 for input and US$0.60 to 1.20 for output, depending on the time of day. A request has three parts: instructions of 4,500 to 11,000 characters (portraits are the longest; this part is cached), one image of about 1,000 tokens, and a reply of a few hundred tokens. At these prices that comes to about a tenth of a US cent per request. The usage page in the app and the providers' consoles show the actual cost.

## Privacy

- The app goes online only for cloud advice. It sends only the shrunken current frame (a JPEG no larger than 1024 px on the long edge) and the numeric signals, and only to the provider you chose.
- API keys stay in the iPhone's keychain. They are never written to logs or code.
- The usage log and the shot log stay on the phone. You can clear them in Settings.
- Photos are saved with add-only access, so the app cannot read the rest of your library.

## Project layout

```
ComposeCoach/
  App/        entry point, settings, CoachModel (decides which suggestion is on screen)
  Camera/     capture, preview, front/back camera, photo capture (writes the evaluation into metadata)
  Analysis/   Vision detectors, brightness sampling, motion (tilt / pitch / held still)
  Scene/      scene kinds and on-device scene detection
  Rules/      quick-check rule engine, suggestion stabilizer, rule-card loading
  RuleCards/  one JSON file of rule cards per scene (bundled)
  Cloud/      Claude / DeepSeek client, prompts, model list, keychain, usage, CloudCoach (when to ask, when to stop)
  UI/         camera screen, settings, shot log, photo check
  Support/    geometry, localization, local log, shot log storage
Config/       shared build settings; Local.xcconfig holds your own signing (not committed)
docs/         rule-card format, demo video
design/       scripts that generate the icon and the demo animation
```

Coordinates in the analysis and the rules are normalized to 0–1, with the origin at the top left of the picture as the photographer sees it (mirrored for the front camera). `NormalizedGeometry` converts them to the raw camera buffer (for metering) and to the portrait preview (for drawing).

## Known limitations

- Scene detection uses heuristic scores and can be wrong on busy scenes. Switch the scene manually when it is.
- Cloud advice needs a network connection and usually takes a second or two. While you move quickly, only the quick checks respond.
- Photo orientation for selfies taken in landscape is not fully tested.
- The quick-check thresholds are hand-tuned and not yet calibrated on a test set.
