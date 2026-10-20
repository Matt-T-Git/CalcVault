# Synthesized design: Liquid Glass vault playback chrome

## Base and grafts

**Base:** Candidate 1 (semantic-slot `[ChromeControl]` + `MediaChrome` + `PlaybackTransport`).
**Cross-judge:** [Arena cross-judge designs](3a690782-b607-451d-a0cd-ee8cd7f7847d) scored 29/30 vs 21/30. Parent agrees on base.
**Why base wins:** one meaning-tagged entry to add a button; deletes four immersive gates and dual `isPlaying` writers; keeps real `Slider` a11y; one `#available` glass file.

**Grafts from Candidate 2:**
1. `PlaybackControlID` typed constants as `ChromeControl.id`
2. Release-mode drop of duplicate ids / one panel per edge
3. `GlassEffectContainer` spacing well below visual transport gap (e.g. 12 vs 36)
4. Animate on structure only, never on time ticks
5. Increase Contrast thicker rim in `VaultGlass`
6. Glyph size = diameter × 0.42
7. AirPlay active tint stays vault accent
8. Pure-function test seam for `controlsBySlot` / fold before restyling

**Rejected from Candidate 2:** id-inferred clusters, ScrollView dock, custom Slider replacement, pressed-only interactive glass, caller `withAnimation`, 900-line single file.

## Product defaults (operator can override)

- Stage 3 keeps today's positions (Done capsule, accessories bottom).
- Stage 4 remaps to example layout: Close `xmark` top leading, options top trailing, PiP+AirPlay top output capsule, adjustments bottom, remaining time on pill, monochrome selected toggles. Title stays top centre (no Apple TV metadata chrome).
- Vertical volume/brightness rails stay (examples' top volume slider deferred).

## Landing sequence (verifiable units)

1. `Design/VaultGlass.swift` + previews (circle, capsule, selected, Reduce Transparency, Increase Contrast).
2. `PlaybackTransport` behind existing `VideoPlaybackControls` (observer + isPlaying read).
3. `MediaChrome` at today's positions; delete old overlay wiring; no ScrollView dock; no ViewThatFits over route-picker slots.
4. Slot remap to example layout + Close string via project localization flow.

## Contracts

Hit-test fallthrough on empty picture. Immersive removes chrome from hierarchy. `media.*` ids. AirPlay = `AVRoutePickerView`, never folds. PiP visible when disabled. Reduce Motion / Reduce Transparency / Dynamic Type / VoiceOver auto-hide off.
