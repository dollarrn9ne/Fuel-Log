# Fuel Log design checklist

A SwiftUI distillation of the free parts of the Appllama app-design skill
(MIT, github.com/Appllama/appllama-skills), with the React Native specifics
dropped and the numbers kept. Use it before calling a screen done. The paid
research service behind the companion skill is not used.

## 1. Native fidelity

- Semantic colours only (`.primary`, `.secondary`, `Color(.systemBackground)`,
  asset-catalog colours with light and dark slots). No literal RGB or hex in views.
- Native controls first: `Toggle`, `Picker` (segmented for 2 to 5 options),
  `Slider`, `DatePicker`, `Menu`/`contextMenu`, `confirmationDialog` for
  destructive confirms, `.searchable`, `.refreshable`. Rebuild a control only
  when the design truly needs it, and then match system timing and haptics.
- One icon family: SF Symbols. No emoji in UI chrome.
- Platform type ramp (`.title2`, `.body`, `.caption`…), never `.system(size:)`
  for anything a user reads. Tabular numerals (`.monospacedDigit()`) for figures.
- Continuous corners (`RoundedRectangle(cornerRadius:style: .continuous)`),
  one radius scale, one shadow system, an 8 pt spacing rhythm.
- Safe areas: status bar, Dynamic Island, home indicator; the bottom call to
  action clears the indicator. Content scrolled under translucent bars fades
  or blurs, never hard-clips.
- Native navigation titles. Haptics tied to user actions, sparingly.
- Tap targets at least 44 pt. Visible pressed states.
- Dynamic Type: no overlap or clipping at XL; accessibility sizes may take an
  extra line rather than truncating.

## 2. Navigation semantics

- Push when the user will come back; replace when back would land somewhere stale.
- Presentation matches meaning: full-screen modal for multi-step tasks, sheet
  for short interruptions (content-sized or `.medium`/`.large` detents),
  overlay for floating content, `confirmationDialog` for destructive confirms.
- One-way flows (finished onboarding, purchases, sign-in) leave the stack so
  back cannot re-enter them.
- Block back only for in-flight irreversible requests and unsaved work.
- Tabs are peers with their own stacks. Swipe-back keeps working.
- On iPhone the dashboard always has one permanent sheet: new dashboard
  presentations attach to `DashboardSheetContent`, never to the outer view,
  and never to a `Section` (a Section's modifiers are copied onto every row).

## 3. Anti-slop

- One accent colour, one grey family, one corner-radius scale, one label per
  intent, consistent emphasis.
- Banned: glowing gradients, glass everywhere, confetti, sparkles, decorative
  emoji, long springs on taps.
- Run the mechanical pre-flight (section 6) before testing.

## 4. Motion

Two families, never mixed:

- **Responsive** (the finger is on it): sheet drag, swipe to dismiss, pull to
  refresh. Springs seeded with release velocity, interruptible, tracking 1:1.
  Dismiss past 30 % of the height or a release velocity over 800 pt/s.
- **Narrative** (system-initiated): entrances, fades, reveals. Ease-out timing
  150 to 350 ms.

Vocabulary, defined once and reused:

| Name | Use | SwiftUI |
|---|---|---|
| SNAP | default | `.spring(duration: 0.4, bounce: 0)` |
| POP | rare celebrations | `.spring(duration: 0.4, bounce: 0.2)` |
| Entrance | first appearance | fade + 220 ms slide, `.spring(duration: 0.22)` |
| Exit | leaving | 150 ms fade |

- Entrances play once on first appearance, not again on back navigation.
- List stagger 40 ms per item, capped at 8 items; beyond that, enter as a block.
- Animate `opacity`, `scaleEffect`, `offset`; avoid animating frame sizes and
  padding.
- Reduce Motion is a requirement: every spatial animation has an opacity-only
  fallback (`@Environment(\.accessibilityReduceMotion)`).
- No fixed-duration close after a fling; no 800 ms springs on taps.
- Target 60 fps on a release build on the slowest supported device; measure
  with Instruments, not by eye.

## 5. Performance budgets

| Metric | Target |
|---|---|
| Transition or gesture frame rate | 60 fps, no dropped frames in key flows |
| Cold start to interactive, mid-tier device | under 2 s |
| Keystroke to visible echo | under 50 ms |
| List fling | no blank rows (`List`/`LazyVStack`, stable identity) |

- Measure the exact slow interaction, change one thing, re-measure. No
  caching or memoisation without profiler evidence.
- Keep input state local; commit to shared state on submit or debounce.
- Defer non-essential startup work past first paint.

## 6. Mechanical pre-flight (count, don't judge)

Grep the app, widget and clip sources. Each count should be zero or have a
written reason:

- `.system(size:` on user-facing text
- `Color(red:` / hex colours / `.white` and `.black` on content
- emoji inside `Text("…")`
- `.cornerRadius(` and `RoundedRectangle` without `.continuous`
- `withAnimation(.linear` / `.easeIn(`
- `duration:` above 0.35 s
- `.onTapGesture` on things that should be `Button`
- fixed `.frame(width:/height:)` around text

Accepted non-zero counts for Fuel Log are recorded in the audit section of
this file when they are reviewed.

## 7. Simulator review loop (definition of done)

Stills are not evidence for motion. For every changed screen:

1. Launch on the primary iPhone simulator, screenshot, inspect the image.
2. Tap every control, enter overlong text, background and foreground, rotate
   if supported.
3. Record the whole flow (`xcrun simctl io booted recordVideo m.mov`), watch at
   speed, then step frames.
4. Conditions: light and dark; Dynamic Type XL; Reduce Motion on; safe areas;
   keyboard show and hide with the focused field visible; back paths including
   edge swipe; empty, loading and error states; background mid-flow; kill and
   relaunch; offline.
5. Checks: nothing clipped by the status area; 8 pt rhythm; optical alignment
   at 2× zoom; both themes readable; entrances once; gestures 1:1; no pops or
   wrong-colour frames; 44 pt targets; press states; correct keyboard types;
   double-taps do not double-submit; persisted state survives relaunch;
   offline actions queue or fail visibly.
6. Fix a few things, relaunch, re-verify before more changes.

Device matrix: latest iPhone Pro (full list); a small notchless iPhone
(compression, reachability); iPad only where the layout is claimed, and the
iPhone Duo for the size-class gated layout.

## 8. Generated image assets

- One visual style and palette for the whole app; same lighting and texture
  wording in every prompt; reject drift.
- Generate at 2× the largest rendered size or more, never upscale; export
  @1x/@2x/@3x; keep screen-level assets under about 200 KB.
- Request the exact surface colour or true transparency; inspect edges at
  400 % for halos; add "no text" to prompts.
- Check every asset on light and dark surfaces; make a variant per theme if
  one shows a halo.
- App icon: 1024 px, no transparency, no pre-rounded corners; must read at 60 px.

## Audit record

### 2026-12-10, first pass (55 Swift files: app, widget, App Clip)

Fixed in this pass: six `.cornerRadius(` and ten `RoundedRectangle` without
`.continuous` (now zero of each); the one `.easeIn` fade (map ready) is
`.easeOut`; Reduce Motion is honoured at the scene root
(`respectingReduceMotion()` in `Fuel_LogApp.swift`, animations drop to
instant state changes); the three tap-gesture rows announce as buttons to
VoiceOver; saving a fill-up or a service fires a success haptic (`Haptics`).

Accepted non-zero counts, with reasons:

| Signal | Count | Why it stays |
|---|---|---|
| `.system(size:)` | 30 | SF Symbol glyph sizes, splash and What's New titles that already scale from a measured size, and widget hero numbers on a fixed canvas |
| `.white` / `.black` | 33 | On-colour text and glyphs over tinted circles, map pins and the splash |
| `duration:` over 0.35 s | 13 | MapKit camera moves (0.5 s, 0.9 s reframe) and date intervals, not UI motion |
| `.onTapGesture` | 4 | One is a map tap with a coordinate; three are list rows that now carry the button trait |
| fixed `.frame(width:/height:)` | 46 | Icon circles, map controls, widget tiles; none wrap body text |

### 2026-12-11, simulator pass (iPhone 18 Pro Max, dark, XXXL; light, AX3)

Screens: dashboard (collapsed and expanded sheet), fill-up and service
forms top to bottom, Settings root, Appearance, Shared Vehicles, About,
vehicle menu, dashboard with Reduce Motion on (recenter tap). No clipped
or truncated text at XXXL; the only truncation is a long station name in
the form's single-line Location field, accepted. Fixed from the pass:

- Dashboard action pills stacked vertically at accessibility sizes; side by
  side they broke "Fuel / Charge" and "Service" mid-word at AX3.
- Shared Vehicles rows used hierarchical `.primary`/`.secondary` inside a
  Button, which resolved against the tint and painted name and status dim
  blue (poor contrast in dark). Now concrete `Color.primary`/`Color.secondary`.
- Editing a service seeded the cost field as "110.0"; now two decimals.

Still open: press states on the custom dashboard buttons.
