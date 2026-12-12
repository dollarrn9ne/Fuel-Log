# Accessibility declarations (App Store Connect)

What to tick in App Store Connect › App Information › Accessibility, and the
evidence behind each answer. Audited 2026-12-11 from source with the three
Apple audit skills (VoiceOver, Dynamic Type, Sufficient Contrast) over the
dashboard, forms, Settings, About, What's New, splash, timeline, charts,
trips, assistant and icon picker, plus a simulator pass at XXXL dark and
AX3 light (see `design-checklist.md`). Fixes from the audit landed the same
day. Re-run the audit when a screen changes materially.

| Feature | Declare | Evidence |
|---|---|---|
| VoiceOver | Yes | Every icon-only button has an explicit label; rows combine into one element with a hint; the card resize handle has an adjustable action; charts carry a spoken label; decorative glyphs are hidden; receipt photos are labelled. |
| Voice Control | Yes | All controls are standard SwiftUI buttons, toggles, pickers and fields with visible or explicit labels, so Voice Control can name them. |
| Larger Text | Yes | Text uses text styles throughout; the only fixed sizes are SF Symbol glyphs or titles fed by `@ScaledMetric`. Dashboard pills stack at accessibility sizes; stat tiles wrap. Verified at XXXL and AX3 on the simulator. |
| Dark Interface | Yes | Semantic colours everywhere; verified at XXXL in dark mode. |
| Reduced Motion | Yes | `respectingReduceMotion()` at the scene root drops animations to instant state changes; verified with the setting on. |
| Sufficient Contrast | Yes | Semantic colours on system backgrounds; pills use `Color.accessibleOrange` / `accessibleGreen` (white large text at 3:1 or better); warnings use `Color.warningText` (about 5:1 on white in light mode); the maintenance banner uses solid white. |
| Differentiate Without Color Alone | Yes | Map pins pair colour with an icon or label; charts have legends and axis labels; status rows pair colour with text. |
| Captions | Not applicable | No audio or video content. |
| Audio Descriptions | Not applicable | No video content. |

## Known exceptions

- Map pin glyphs (white symbol on the coloured circle) sit near 2.2:1 for the
  orange and green cases. They are decorative: the pin's title is the label
  and the stop detail repeats everything. Classic pins use Apple's artwork.
- Coloured section icons in Settings and What's New are supplementary to
  their text and are hidden from VoiceOver.
- The App Clip and widgets were not part of this audit.

## How to re-check

1. Run the three `xcode-integration:accessibility-*-specialist` skills over
   the changed files.
2. Simulator: `xcrun simctl ui <udid> content_size accessibility-extra-large`
   and `appearance dark`, screenshot the dashboard, a form and Settings.
3. Reduce Motion is toggled in the iOS Settings app on the simulator; the
   dashboard recenter should jump without animation.
