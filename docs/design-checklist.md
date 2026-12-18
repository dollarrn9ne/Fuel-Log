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

## 9. Fluid interfaces (after Emil Kowalski's apple-design skill)

Restated from the `apple-design` skill in github.com/emilkowalski/skills
(MIT, © 2026 Emil Kowalski), itself a web translation of Apple's WWDC
talks: *Designing Fluid Interfaces* (2018), *The Details of UI Typography*
(2020), *Designing Audio-Haptic Experiences*, *Principles of Great Design*
(2026). The skill targets CSS and pointer events, so it is not installed
as a dependency; the rules that carry over to SwiftUI are kept here, with
the numbers. Added 2026-12-17.

The through-line: motion starts from the value on screen, inherits the
finger's velocity, projects momentum forward, and can be grabbed and
reversed at any instant. Springs give all four for free.

### Response and manipulation

- Feedback on touch-down, never on release: `PressFeedbackButtonStyle`
  (scale 0.97, 100 ms ease-out; opacity only under Reduce Motion) on every
  custom button. Native styles already do this.
- Audit every latency on the input path: debounces, artificial timers,
  waits for a transition to finish. Each one is a regression.
- During a drag, slider or sheet move the UI tracks 1:1 the whole way, and
  respects where the finger grabbed, not the element's centre.
- Keep a short position/time history during a drag; the release velocity
  comes from it.

### Interruptibility and springs

- Never lock input during a transition. A user grabs a closing sheet and
  it follows the finger from where it is, not after it finishes closing.
- Animate from the presentation value, never the target. Springs do this
  by default; fixed-duration `.easeInOut` on a gesture-driven value cannot.
- Blend velocity on reversal instead of hard-cutting it; split 2D motion
  into independent x and y springs.
- Think in damping ratio and response, not duration:

| Interaction | Damping | Response | SwiftUI |
|---|---|---|---|
| Default UI (menus, reveals) | 1.0 | 0.3 to 0.4 s | `.spring(duration: 0.35, bounce: 0)` |
| Momentum (flick, throw, drag release) | ~0.8 | 0.3 to 0.4 s | `.spring(duration: 0.4, bounce: 0.2)` |
| Drawer / sheet | 0.8 | 0.3 s | `.spring(duration: 0.3, bounce: 0.2)` |

  Bounce only when the gesture carried momentum. Overshoot on a menu that
  merely faded in is wrong; on a card that was flicked it is right.
- Hand the release velocity to the spring (`.spring(...)` with
  `initialVelocity`, or `withAnimation(.interactiveSpring)` in a gesture).
- Project momentum before choosing a target: `endpoint = position +
  (v / 1000) * d / (1 - d)` with `d = 0.998` (UIKit's normal deceleration;
  0.99 for snappier), then snap to the stop nearest the endpoint. Not
  `v² / 2a`.
- Rubber-band at boundaries, never hard-stop:
  `(overshoot * dimension * 0.55) / (dimension + 0.55 * |overshoot|)`.
- Gesture feel: 10 pt hysteresis before committing to a direction, cancel
  by dragging away and back, recognise all plausible gestures from the
  first move and drop the losers, pay the double-tap delay only where a
  double tap exists.

### Spatial consistency

- Enter and exit along the same path; a panel that slides in from the
  right leaves to the right.
- Anchor a menu, popover or sheet to the element that opened it (scale
  from the trigger, not the centre).
- Intermediate frames point at the outcome; a value in flight telegraphs
  where it lands.

### Materials and depth

- Translucent chrome is a floating layer with content scrolling under it,
  not an opaque strip that consumes height.
- Never stack a light translucent surface on another: legibility
  collapses. Glass cards go on the map or a sheet material, never on glass.
- Bigger surfaces read thicker (more blur, deeper shadow) than chips.
- A modal task gets a dimming scrim and pushes the background back; a
  parallel, non-blocking panel gets translucency and offset without one.
- Text over material: heavier weight, a touch more tracking, no flat grey.
  Colour belongs on a solid layer, not the translucent foreground.
- Scroll-edge fades where content meets floating chrome, not 1 pt
  dividers (see the dashboard sheet's melting header).
- Glass arrives as a material: animate blur and scale together on enter
  and exit, not opacity alone.

### Feedback across senses

- Causality: fire on the event that caused it (the toggle flipping, the
  item snapping home) and match its physicality.
- Harmony: visual, sound and haptic on the same frame.
- Utility: success, error, commit, snap. Nothing else, or people tune it
  all out.

### Accessibility settings

- Reduce Motion: cross-fade or static change instead of slide, spring or
  parallax; drop overshoot; keep the opacity and colour changes that carry
  meaning (`respectingReduceMotion()` at the scene root; check scroll-
  driven effects separately, they bypass transactions).
- Reduce Transparency (`accessibilityReduceTransparency`): raise surface
  opacity and drop blur; `glassEffect` and materials go solid.
- Increase Contrast (`colorSchemeContrast == .increased`): near-solid
  surfaces with a defined contrasting border.
- No ambient loops near 0.2 Hz (one cycle per 5 s); no full-screen moving
  backgrounds; ease dark/light theme changes; large moving surfaces go
  semi-transparent while they travel.

### Typography

- Tracking is size-specific: negative on display numbers and titles
  (about -0.02 em, `.tracking(-0.6)` at 30 pt), near zero on body, slightly
  positive on captions. One fixed value is wrong somewhere.
- Leading tracks size inversely: tight on large text, looser on body.
- Hierarchy from weight, size and leading together; emphasise with weight
  before size.
- System font with the text-style ramp; Dynamic Type scales the layout
  with the text (`@ScaledMetric` for spacing that must follow).

### Principles to reason with

Purpose (decide what not to build), Agency (choices, easy undo, confirm
only the irreversible), Responsibility (ask for data at the moment of
need; anticipate misuse), Familiarity (same look, same behaviour, same
place), Flexibility (platform, context, ability, personalisation),
Simplicity, not minimalism (hierarchy makes the main thing obvious; the
common path first, advanced one level down), Craft (every value
defensible; jitter and misalignment read as carelessness), Delight (the
result of the other seven).

- Four kinds of feedback: status, completion, warning, error. Validate
  inline, not on submit.
- Every screen answers: where am I, where can I go, what is there, how do
  I get out.
- A control sits next to what it changes and is arranged like it. A label
  that explains a control marks a weak mapping.
- Specific labels over safe ones ("Trends", "Service Logs"), never "Home".
- Prototype interactively, design motion with the visuals, review motion
  frame by frame.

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

Press states on the custom dashboard buttons: closed in the 2026-12-17 pass.

### 2026-12-17, fluid-interface pass (section 9 applied)

- Press feedback: `PressFeedbackButtonStyle` (`.pressFeedback`, ViewExtensions.swift)
  on the quick-action pills, the four header icons, the map controls and
  scope menu, the Trends row, and the floating close buttons in Trends &
  Charts and Settings. Scale 0.97 and a small dim, 100 ms ease-out; dim
  only under Reduce Motion.
- Reduce Transparency and Increase Contrast: all glass goes through
  `GlassSurface` (`applyLiquidGlassOrBackground`, `glassCircle()`): solid
  fill under Reduce Transparency, a 1 pt `Color.primary` 35 % border under
  either setting (the solid fills alone let the header icons and the
  search field vanish into the sheet). The dashboard sheet's
  `panelBackground` goes solid under both settings: the system draws
  clear glass as a mid grey under Increase Contrast (black text on
  #636363, simulator 2026-12-17).
- Tracking on display numbers: -0.4 on the dashboard stats grid (title2),
  -0.6 on the 30 to 32 pt widget hero numbers, -0.7 on the Siri snippet
  and the trip cost calculator total, -0.8 on the 40 pt Trends hero.
- Translucent stacking: the dashboard sheet is clear glass over the map
  and the cards inside it (Trends row, search, log rows) are glass too.
  Accepted for now: the system dims behind the sheet, legibility was
  checked on device through December, and the look is the user's
  deliberate choice. Revisit if a lighter sheet ever reads badly.
- Scroll-edge fades: the only floating chrome over scrolling content is
  the dashboard sheet's melting header, which masks instead of dividing.
  The 24 `Divider()` uses are row separators inside cards, settings lists
  and menus, not borders under floating chrome; `VehicleChartsView` line
  ~364 uses a literal white 10 % divider between charts (pre-existing,
  on the `.white` count).
- Ambient loops: none. The charging Live Activity fills a
  `ProgressView(timerInterval:)` once; the dashboard's one-second
  `TimelineView` only polls Duo's reserved regions and draws nothing.
  No `repeatForever` anywhere.
- Momentum projection, rubber-banding and velocity hand-off: the sheet
  and the map are system controls that already do this; the app has no
  custom drag gesture to apply them to.
