# Strategic modal text: Windows A/B, 2 January

## Player-visible issue and fix

The actual Windows captures of #437 exposed a severe, viewport-dependent text
blur when the strategic frame compensates for the canvas stretch. In a 390x740
window even the ordinary retinue names and confirmation button were difficult
to read. The map itself was sharp. Godot's default FontFile raster oversampling
follows the viewport, not a Control's extra scale. The fix gives only scaled
strategic modal subtrees a single shared private copy of the existing vector
font at explicit 1x oversampling. The normal theme and font are unchanged;
no global renderer or canvas scale changes. Retinue and base title size becomes
20 only below 520 design units to preserve whole-word wrapping in a portrait
window.

## Exact evidence

- Baseline: #437 commit `1fd1f1e1453e68f2c0f25c96c54dd152cfa90167`;
  [actual Windows captures](https://github.com/Andrey-Sema/Black_day/actions/runs/53262377882/artifacts/18450744262).
- Font source only: `a29e1f3c115f5b304fb8d5c710c3d745026b5922`, tree
  `98fd836e7d56a18478a80850a7ce533e6cd51426`. Exactly 3 UI files and the
  targeted UI test. The capture branch adds only the 3 QA harness files.
- [Font A/B capture run](https://github.com/Andrey-Sema/Black_day/actions/runs/53264072375),
  exact QA SHA `c4b2b75a42aa01f78841c26aec8addfb6e024bf6`.
  [Raw PNG artifact](https://github.com/Andrey-Sema/Black_day/actions/runs/53264072375/artifacts/18451652361)
  verified 17,567,302 bytes, SHA-256
  `17c4375af1fc92d76cfd7275f530e2bfcc74ed3df45aa3ebfdb012547359db43`;
  ZIP CRC clean.
- Godot 4.7.2 stable official Windows, GL Compatibility, OpenGL3 ANGLE on
  Microsoft Basic Render Driver (software). This is an actual rendered Windows
  frame proof, not a physical Android GPU or desktop FPS measurement.

The same deterministic harness captures authored story intro, choice preview,
recorded consequence, journal, friendly muster, roadmap and actual pending
battle retinue; training/base is explicitly a fixed UI fixture, not an
independently played expedition. Narrow sizes also include the resources tab.

| Window | Actual raw PNGs | Exactly unchanged PNG pixels | Observation |
|---|---:|---|---|
| 1920x1080 | 8/8 | 8/8 frames, zero differing pixels | Desktop unchanged |
| 1280x720 | 8/8 | Map | Crisp modal text, full 10-unit fixture |
| 740x380 | 9/9 | Map | Readable controls and labels, 2 complete unit rows |
| 390x740 | 9/9 | Map | Readable Cyrillic, whole-word heading, 3 complete unit rows |

All 34 PNGs verified at their exact dimensions. Each roadmap is pixel-identical
across the corresponding before/after resolution; none of the 8 full-resolution
frames changed a single decoded RGB pixel. The 23 scaled-modal frames change
as intended, with clearer glyphs. The separate narrative ordering problem in a
short window (illustration before text) is still present in **this isolated
font-only A/B** and must be checked again with the separately owned story fix.

## Test evidence

- Existing #437 red run of augmented targeted UI suite: 8 passed / 1 failed,
  because the scaled frame still used the original auto-oversampling font
  and the first portrait heading word was wider than its available width.
- Font-only candidate: 9/9 targeted, 46/46 adjacent (including native battle
  outcomes and strategic story modal/journal), lint 1,380 GDScript files.
- Headless geometry checks preserve full 44px strategic retinue CTAs and
  54px portrait recruit control; verify restored desktop theme, unchanged
  original FontFile, shared scoped font identity, PopupMenu and SpinBox.
- Actual Windows rendered images prove the font visual fix. No claimed FPS,
  memory consumption, physical Android readability, gameplay balance or
  complete manual chapter playthrough.

## Owned production diff

- `src/ui/strategic_retinue_layout.gd`
- `src/ui/strategic_retinue_panel.gd`
- `src/ui/strategic_base_panel.gd`
- `tests/sim/test_strategic_retinue_panel.gd`

No campaign, save schema, content, arithmetic, C++ ABI, export or global
theme edits. QA-only capture workflow/tools are not production changes.
