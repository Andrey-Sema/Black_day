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

Next: diagnose compiled candidate with guard disabled, run all seven maps and both zooms, verify regression bounds outside court, and test actual gameplay render if accepted. No production changes authorized by this report.