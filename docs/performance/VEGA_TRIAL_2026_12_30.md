# Vega: первое физическое A/B шейдера земли, 30.12.2026

Эксперимент **не включён в игру**. Изолированный checkout `b06280ad9302ca08e3eef430296bfa492dce9277`, Godot 4.7.2 official, Windows, GL Compatibility OpenGL 3.3 Core 24.3.1.240216, AMD Radeon Graphics (Vega, Ryzen 3 PRO 4350G), 1920×1200. Исходный Godot ZIP SHA256 731980f9608d61333e5baf54a2ef17210acc7a538446c0cb9969f002aca1e953. Исходник shader SHA256 09bac4d28833aa5c9a5017951cf32dfc8518ec1707ecaafb235edf76f1ba2513, candidate f7667cd19458ab172670e992f5cf454f919aadaa2c5f1588b7d0194b45722b2c. Игра была закрыта; отдельный профиль, никакого изменения установленных настроек и сохранений.

## Salt Road, zoom 1.05, 100% detail

Изолированная отрисовка земли, без бойцов/UI/симуляции. ABBA, четыре блока по 36 кадров после прогрева. Не равно FPS всей игры.

| Mode | GPU block p50 A1 | B1 | B2 | A2 | Average of A/B block medians | Change |
|---|---:|---:|---:|---:|---:|---:|
| stationary | 50.473 | 40.526 | 40.224 | 49.564 | 50.019 → 40.375 ms | −19.28% |
| pan + clock | 40.603 | 36.241 | 36.612 | 41.300 | 40.952 → 36.427 ms | −11.05% |
| outside + clock | 29.104 | 29.515 | 29.313 | 29.274 | 29.189 → 29.414 ms | +0.77% |

All blocks have 36 GPU samples and 36 draws. The outside run has zero skipped eligible centers; small overhead measured, not assumed absent. 10/10 direct RGBA SHA256 comparisons equal, exit 0. Original wall-clock p50 average of A medians stationary52.312ms vs B42.576ms; not a full-game FPS benchmark.

## Salt Road, zoom 0.65, 100% detail

Two independent runs stopped at the same pan-west mismatch after six exact pairs. A/A and B/B repeating hashes were identical across launches:
- A `586bcf07c0480a8ac8fd11c8309628102a33b5a44e48eb8d860a2357595e7146`
- B `2849e3cd6e9204a24dffbdc350a902d61a6d7ecd60535c8c96b6082a1f9cf1c8`
- 2 / 2,304,000 pixels (0.000086806%), one RGB channel differs by 1/255 in each; alpha unchanged.
- Coordinates x288 y507: (107,92,64,255) → (108,92,64,255); x288 y511: (117,107,47,255) → (117,107,46,255).
- Both pixels are far outside guarded court core, consistent with deterministic driver/compiler rounding; not proven cause. Exit 2 strict equality guard; no timing result at zoom 0.65.
- Original PNGs were analyzed by a direct PNG RGBA decoder, no resampling. Strict parity is NOT met for full matrix; no release approval.

Console log fingerprints (without publishing system paths or raw logs): 1.05 b10b302afb9bc79095199ac741160d0c8eef28cb5ff76d2e0427ab5ccd76327f; 0.65 0a79aebf7480e0bc2a7a2b3f287d396fda87e0d6a4104b809a27e82e45b33a66; 0.65 repeat 2e30bbc4e352faac56cad9ec433f13add8930f2e4597056e4bb02f498c2dcb07.

The planned diagnostic and all-map trial were subsequently completed below.

## Extended physical matrix, seven fortresses, 0.65 and 1.05

14 scene/zoom groups, 10 actual camera views each (140 RGBA comparisons), 3 modes with ABBA at 36 measured samples each after 20 warm-up frames: 168 timing blocks, **6048/6048 GPU samples**. Same renderer, source, candidate and full detail as above. Trial-only harness continues after unequal comparisons, saves both PNGs and exits 2 if any unequal; other proof failures remain fatal. No production shader, settings or saves changed. Work PC released after the run.

### GPU p50 (mean of two block medians, milliseconds)

| Fortress | Zoom | Still A→B (change) | Pan + clock A→B | Outside + clock A→B |
|---|---:|---:|---:|---:|
| Raven Keep | 0.65 | 39.017→35.852 (−8.11%) | 37.831→34.808 (−7.99%) | 28.588→28.931 (+1.20%) |
| Raven Keep | 1.05 | 48.772→40.591 (−16.77%) | 40.001→36.076 (−9.81%) | 28.701→28.924 (+0.78%) |
| Salt Road | 0.65 | 39.288→36.058 (−8.22%) | 38.311→35.175 (−8.18%) | 28.910→29.190 (+0.97%) |
| Salt Road | 1.05 | 49.260→40.199 (−18.39%) | 40.645→36.306 (−10.68%) | 28.950→29.285 (+1.16%) |
| White Mill | 0.65 | 41.210→37.839 (−8.18%) | 40.280→37.015 (−8.11%) | 31.357→31.657 (+0.96%) |
| White Mill | 1.05 | 51.984→42.349 (−18.53%) | 42.300→37.350 (−11.70%) | 31.388→31.646 (+0.82%) |
| Linden Gate | 0.65 | 42.157→38.580 (−8.48%) | 40.936→37.163 (−9.21%) | 30.812→31.093 (+0.91%) |
| Linden Gate | 1.05 | 51.203→40.889 (−20.14%) | 43.187→38.060 (−11.87%) | 30.819→31.367 (+1.78%) |
| Cinder Yard | 0.65 | 45.506→42.978 (−5.56%) | 44.336→41.941 (−5.40%) | 35.787→36.201 (+1.16%) |
| Cinder Yard | 1.05 | 55.968→47.992 (−14.25%) | 46.715→42.919 (−8.13%) | 35.130→35.512 (+1.09%) |
| Pale Bridge | 0.65 | 39.210→35.022 (−10.68%) | 37.775→34.378 (−8.99%) | 29.322→29.575 (+0.86%) |
| Pale Bridge | 1.05 | 49.323→39.783 (−19.34%) | 40.355→35.672 (−11.61%) | 29.420→29.681 (+0.89%) |
| Bellfoundry | 0.65 | 39.605→36.412 (−8.06%) | 39.088→35.311 (−9.66%) | 29.029→28.593 (−1.50%) |
| Bellfoundry | 1.05 | 48.990→39.437 (−19.50%) | 40.831→36.334 (−11.01%) | 28.431→28.695 (+0.93%) |
| **Mean 0.65** | | **40.856→37.534 (−8.13%)** | **39.794→36.542 (−8.17%)** | 30.544→30.748 (+0.67%) |
| **Mean 1.05** | | **50.786→41.606 (−18.08%)** | **42.005→37.531 (−10.65%)** | 30.405→30.730 (+1.07%) |

These are GPU times of the isolated terrain viewport only; neither whole-game FPS nor other hardware performance has been measured.

### Exact pixel comparison

**137/140 pairs exact**, strict exit 2. Exactly 5 pixels differ across 322,560,000 corresponding pixels, each one RGB LSB (max abs channel=1/255), no alpha difference. 70/70 at 1.05 exact; all differences are in pan-west at 0.65:
- Raven Keep: (288,497) (125,111,66,255) → (125,111,67,255), 1 pixel.
- Salt Road: (288,507) (107,92,64,255) → (108,92,64,255); (288,511) (117,107,47,255) → (117,107,46,255), 2 pixels.
- Bellfoundry: same coordinates and values as Salt Road, 2 pixels.
- Full matrix console SHA256 e48907bcbbd139f4f67ce9e14bc13e26bdbbc4340ea635e6aa25d39d3a413d89.

### Diagnostics

With candidate guard uniform set to zero so the runtime skip never executes, Salt Road pan-west reproduced identical A/B hashes from the original mismatch. An alternate early return guard inside `paint_outskirts()` (candidate SHA b968da9c3a4a16bbec21872e379d69af60dc78d7bdfcf1be947a8440eb36a278) also reproduced identical mismatch. The former rules out the runtime skipped work as a necessary cause, supporting compiler/codegen numerical rounding. Exact internal driver mechanism is unproven. The five-pixel deviations are imperceptible; strict equality still fails. Author decision pending on a narrow 1-LSB numerical tolerance for this specific shader (not general image tests). Do not ship until that decision and integrated testing.
