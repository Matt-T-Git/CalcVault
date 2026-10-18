# Cross-judge verdict: Liquid Glass vault playback chrome

Judge family: Claude. Bias declared up front: structural extensibility and contract preservation over cleverness.

I checked both designs against the current source (`Vault/MediaViewer.swift`, `Vault/VideoPlaybackControls.swift`, `Vault/AirPlayRouteButton.swift`). Candidate 1's description of today's code is accurate. There are four `!isImmersive` gates in `MediaViewer`. `isVideoPlaying` is written by `VideoPlaybackControls` through a binding and also by `MediaViewer` in six places (player change, interruptions, stop paths). The skip badge x-offset is arithmetic on `playSide`, `transportSpacing`, and `skipSide`. Accessories sit in a horizontal `ScrollView`. Today the only `media.*` identifiers are `playPause`, `skipBack`, `skipForward`, `playbackPosition`, `brightness`, `volume`, `fitFill`, `pictureInPicture`, and `airPlay`. There are no UI tests that reference them.

## Scores

| # | Criterion | Candidate 1 (semantic-slot manifest) | Candidate 2 (chrome score) |
|---|---|---|---|
| 1 | Extensibility | **5** | **3** |
| 2 | Visual fidelity | **5** | **4** |
| 3 | Contract preservation | **4** | **4** |
| 4 | Interface depth | **5** | **3** |
| 5 | Animation | **5** | **3** |
| 6 | iOS 18 fallback | **5** | **4** |
| | **Total** | **29 / 30** | **21 / 30** |

### Candidate 1, criterion by criterion

1. **Extensibility, 5.** Adding a control is one factory call with a slot chosen by meaning. The caller picks the slot explicitly, so grouping never depends on a distant switch keyed on the id. Speed and captions both fit without any chrome edit. Overflow folds into a "More" menu instead of scrolling off-screen. A bespoke control needs a new `Kind` case, which is the right kind of friction.
2. **Visual fidelity, 5.** Transport is three glass circles. Each slot is a circle when it has one control and a capsule when it has several. The timeline is a pill with `−remaining` and a track that thickens while dragging. The rim is 0.75pt. "On" is monochrome. Picture in Picture and AirPlay move to the top, beside dismiss, which matches both example images. The title stays top centre, so it borrows none of the Apple TV metadata chrome.
3. **Contract preservation, 4.**
   - Every hard contract in the rubric holds, and several get stronger. The four immersive gates become one `isVisible` argument, and hidden chrome is still removed from the hierarchy. The non-hit-testing clear root is kept. `media.*` identifiers are kept, AirPlay stays an `AVRoutePickerView` that can never fold, and Picture in Picture stays visible while dimmed. Reduce Transparency, Reduce Motion, and Dynamic Type are all addressed.
   - The timeline keeps a real `Slider` through `.accessibilityRepresentation`, so VoiceOver, Voice Control, and Full Keyboard Access keep system behaviour.
   - I docked one point because it also changes soft contracts. "Done" becomes an `xmark` (this needs a new localized string). Toggles lose `theme.vaultAccent`. Controls move position. The colour scheme is forced to dark. Top-bar taps now restart the auto-hide countdown.
4. **Interface depth, 5.** The public surface is one six-argument initialiser plus four factories. Behind it sit the slot-to-position mapping, grouping, circle-or-capsule shape, folding, side panels, scrim, hit-test rules, motion, and the iOS 18 / iOS 26 split. `PlaybackTransport` keeps all AVFoundation detail inside one file.
5. **Animation, 5.** `ChromeMotion` and `VaultGlassButtonStyle` are the only two owners of motion. They give zone-specific slide or settle springs, glass materialize, a circle-to-capsule morph through `glassEffectID`, symbol replace and rotate effects, a badge anchored to its own button that counts up, and a light haptic. Every row of the motion table has a Reduce Motion fallback.
6. **iOS 18 fallback, 5.** `VaultGlass.swift` is the only `#available(iOS 26, *)`, and the invariant is written down. `GlassEffectContainer`, `glassEffectID`, and `glassEffectTransition` are each wrapped, with defined no-op fallbacks.

### Candidate 2, criterion by criterion

1. **Extensibility, 3.** Appending a `PlaybackAccessory` does add a button. But the button's group is inferred by `ChromeCluster.inferred(id)`, a switch over hard-coded ids. Any new control that should join an existing group needs an edit in a second file, and every unknown id lands in a shared `.extra` capsule. Rail edge is also inferred from the id. The dock is still a horizontal `ScrollView`, so overflow hides controls instead of folding them.
2. **Visual fidelity, 4.** It has circles, capsules, a pill timeline, a 1pt rim, and a ring for the selected state. Container spacing is chosen so the transport circles do not blob. "Done" stays a text capsule, and Picture in Picture and AirPlay stay in the bottom dock. That is less like the examples, but defensible. The level fill keeps the accent colour.
3. **Contract preservation, 4.** This is the most conservative call-site change. It keeps Done, keeps positions, and keeps the `isPlaying` binding and `.id(ObjectIdentifier)`. It keeps `.opacity` transitions with removal from the hierarchy, and typed `PlaybackControlID` raw values keep the identifiers. I docked one point for two things:
   - It replaces `Slider` with a custom adjustable element with ±5s steps. Voice Control and Full Keyboard Access lose the system slider behaviour.
   - It keeps two immersive gates and the split `isPlaying` ownership.
4. **Interface depth, 3.**
   - Score types are `fileprivate`, which is genuinely good encapsulation. But the caller still wraps each toggle in `withAnimation(VaultChromeMotion.toggle(reduceMotion:))`, so animation policy leaks out to `MediaViewer`.
   - The caller still writes `isPlaying` and still hand-builds the top bar with glass styles.
   - `VaultGlassVessel`, `VaultGlassButtonStyle`, `VaultGlassShape`, and `VaultChromeMotion` are all public.
   - The rubric asks for a small surface that hides animation policy. This one hides grouping and glass, but not motion.
5. **Animation, 3.** All motion is `easeInOut` 0.25s or 0.45s, and every case collapses to `nil` under Reduce Motion. There are no springs, no materialize, and no morph between circle and capsule. Interactive glass is switched on only while pressed, which misuses `.interactive()`: it should be always on, and the system then drives the press. Keying animation on `morphology` so time ticks never restart springs is a good idea.
6. **iOS 18 fallback, 4.** `VaultGlass.swift` is described as the only glass implementation. But the transport adds "`GlassEffectContainer` only on iOS 26" inside `VideoPlaybackControls`, which is a second availability site outside the shared primitive. Also, the sketch's `Morphology` holds an array of tuples, and tuples cannot be synthesized as `Equatable`, so as written it does not compile.

## Recommended base

**Candidate 1, the semantic-slot control manifest with player-owned transport.**

- **Extensibility is structural.** The caller states a meaning (`slot`), and one switch in `MediaChrome` maps meaning to position. Candidate 2 infers grouping from a list of id strings that someone has to keep in sync. Candidate 1's approach survives the next ten buttons; Candidate 2's quietly degrades into an ever-growing `.extra` capsule.
- **It removes the policy that is duplicated today instead of repainting it.** Four immersive gates become one. Two writers of `isPlaying` become a single KVO read from the player, which is the real merge point, since Picture in Picture and the system also change the rate. The hand-computed badge offset becomes an overlay on its own button.
- **It preserves the contracts that matter more faithfully.** It keeps a real `Slider` as the accessibility representation. AirPlay can never fold. Picture in Picture stays visible while dimmed. Only one file can compile-break the iOS 18 deployment.
- **It is deeper.** The caller supplies data and nothing else: no materials, no shapes, no animations, no `#available`.

The cost is scope. Candidate 1 is a structural rewrite, not a repaint. The risks below are mostly about landing it safely, not about the shape being wrong.

## Grafts from loser

These are worth taking from Candidate 2 into Candidate 1:

1. **Typed identifiers.** Adopt `PlaybackControlID` (`RawRepresentable` with static constants for every existing `media.*` id) as the type of `ChromeControl.id`. Candidate 1 already fixes `media.airPlay` in its factory. Typed constants extend that protection to every built-in control and stop typos in call sites. Unknown ids still work through `init(rawValue:)`.
2. **Release-mode validation at the boundary.** Candidate 1 only asserts on duplicate ids and clashing panel edges in debug builds. Take Candidate 2's rule as the defined release behaviour: drop the later duplicate, and keep one panel per edge. That keeps the assertion in debug and makes release deterministic.
3. **Glass-container spacing smaller than the visual gap.** Candidate 1 sketches `VaultGlassGroup(spacing: 28)` around `HStack(spacing: 28)`. At equal spacing, Liquid Glass circles can lens into one blob at rest. Take Candidate 2's rule: container spacing well below the layout gap (it uses 12 against 36). Bake this into `TransportCluster`, not into the caller.
4. **Animate on structure only.** Key the iOS 18 frame animation for circle-to-capsule (and any slot-shape `.animation`) on a derived structural value: slot, count, ids, and symbols. Never key it on anything touched by the 0.2s time observer. Candidate 1 mostly does this already, because transport state lives in the model. Making it explicit protects against regressions.
5. **Increase Contrast rim.** Candidate 2 reads `colorSchemeContrast` and raises the rim to 50%. Candidate 1's `VaultGlass` only handles Reduce Transparency. Add Increase Contrast inside the primitive.
6. **One scaled metric per circle.** Derive glyph size from diameter (`diameter * 0.42`) instead of a separate `@ScaledMetric` for the symbol. That removes two pairs of metrics that can drift apart in `TransportCluster`.
7. **AirPlay active tint stays accent.** This settles Candidate 1's open question. The system uses colour to signal an active route, and the AirPlay glyph cannot be restyled anyway.
8. **A pure-function test seam on today's list.** Candidate 2 checks a pure grouping function against today's exact accessory list before restyling anything. Do the same for Candidate 1's `controlsBySlot` and `foldChromeControls`, alongside its existing `ChromeControlTests`.

Do **not** graft:
- cluster or rail-edge inference from the id
- the `ScrollView` dock
- the custom adjustable track that replaces `Slider`
- interactive glass switched on by `isPressed`
- `withAnimation` written by callers
- the single 900-line file

## Risks

### Candidate 1 (recommended base)

- **Over-scope (highest risk).** It adds six new files, deletes `VideoPlaybackControls`, introduces the `PlaybackTransport` model, removes the `isVideoPlaying` binding, moves dismiss, Picture in Picture, and AirPlay, renames "Done" to an `xmark` "Close" (a new localized string), drops the accent on toggles, and forces dark mode. That is many behaviour changes in one diff. **Mitigation:** land it in stages, each with previews.
  1. `VaultGlass` alone.
  2. `PlaybackTransport` behind the existing views.
  3. `MediaChrome` with today's positions, so `.dismiss` maps to top trailing "Done" and `.output` and `.adjustments` map to the bottom.
  4. The slot remap to the example layout, as a one-switch change. This is exactly the change semantic slots make cheap. Treat Done versus `xmark` as a product decision, not part of the structural change.
- **Hit-testing with `ViewThatFits` and the route picker.** `ViewThatFits` builds n−1 candidate capsules to measure them. When a slot contains `.routePicker`, that can create several `AVRoutePickerView` instances and several elements carrying `media.airPlay`, and it re-measures UIKit views on every render. **Mitigation:** fold with a custom `Layout` that takes the measured width, or restrict folding to slots without a route picker. The design's own rule is that the output slot never folds below two inline controls, so let `.output` skip `ViewThatFits` entirely.
- **Hit-testing in the top zone.** "Leading and trailing columns take equal flexible width" must stay pure `.frame(maxWidth:)`, with no `.contentShape` or background on those frames. Otherwise a full-width strip at the top starts swallowing the page tap that toggles immersive. Write that rule as an invariant next to the root `allowsHitTesting(false)` rule.
- **Split ownership of motion (residual).** `MediaChrome` animates its own appearance with `.animation(motion.chrome, value: isVisible)`. But `MediaViewer`'s auto-hide and level-hide tasks still wrap `isImmersive` in `withAnimation(.easeInOut(0.45))`, and `toggleImmersive` and the page change use their own 0.25s. That leaves two owners of the show/hide curve. **Mitigation:** strip `withAnimation` from those writers, or route them through `ChromeMotion`.
- **Split ownership of playback state (residual).** `rate` KVO can arrive off the main thread (the design handles this). There is one frame after a player change where `transport` still points at the old player (the design names this). `.task(id: ObjectIdentifier(player))` can collide if a deallocated player's address is reused. **Mitigation:** gate the chrome on `transport.player === activePlayer`, and key the task on a token that only ever increases.
- **Hand-synced pieces that remain.** Only one open panel is allowed per edge, enforced by an assertion. The slot-to-position switch is the single intended mapping. Both are acceptable once graft 2 adds release-mode validation.
- **Importable internals.** `TransportCluster` and `TimelinePill` are internal because the app is a single target. This is acknowledged and acceptable, but the doc comment should state that `MediaChrome` is the only intended host.
- **Not a shallow module.** Not a red flag here: the six-argument initialiser hides the most policy of any option considered.

### Candidate 2 (not recommended)

- **Hand-synced list (structural).** `ChromeCluster.inferred` and the rail-edge rule both switch on hard-coded ids. Every new control's placement depends on someone remembering to edit a switch in another file, and forgetting fails silently into `.extra`.
- **Split ownership kept.** `isPlaying` is still written through the binding by the view and directly by `MediaViewer`, while Picture in Picture and the system change the rate behind both. The design names this and declines to fix it.
- **Leaky interface.** Callers own `withAnimation(VaultChromeMotion…)`. Two immersive gates remain (top bar and stage). The top bar is still hand-built.
- **Hit-testing.** The bottom dock stays a horizontal `ScrollView` with `scrollClipDisabled`. That makes a scroll-capturing strip up to 680pt wide just above the timeline, and controls can still hide off-screen.
- **iOS 26 leak.** There is a second `#available` site for `GlassEffectContainer` outside `VaultGlass.swift`.
- **Accessibility regression.** The custom adjustable track replaces `Slider`, which drops system Voice Control and Full Keyboard Access behaviour on `media.playbackPosition`.
- **God file and indirection.** About 900 lines in `VideoPlaybackControls.swift`. The `StageEvent` dispatcher looks accessories up by id, which adds indirection without hiding much.
- **Sketch correctness.** `Morphology` cannot synthesize `Equatable` over an array of tuples. Interactive glass switched on only while pressed contradicts how system interactive glass works.

## One-paragraph verdict

Take **Candidate 1** as the base. Its organising idea is a flat `[ChromeControl]` list where each control names its slot by meaning, plus a playback model that reads the player and is never written by views. That makes adding a button a single data entry, and it deletes the duplicated policy that exists today: four immersive gates, two writers of `isPlaying`, and the hand-computed badge position. The whole iOS 18 / iOS 26 split sits behind one primitive. Candidate 2 has real strengths: it is conservative at the call site, its score types are `fileprivate`, and it keys animation on structure only. But it moves grouping knowledge into a switch over id strings that has to be kept in sync, keeps the scrolling dock and the split `isPlaying`, leaves animation policy with the caller, and swaps the system `Slider` for a weaker custom element. Candidate 1's real risk is scope, not shape. Land it in stages, starting with `VaultGlass`, then the transport model, then `MediaChrome` at today's positions, then the slot remap. Replace the `ViewThatFits` fold where a route picker is present. Take Candidate 2's typed ids, release-mode validation, Increase Contrast rim, spacing rule for the transport circles, and accent tint for AirPlay.
