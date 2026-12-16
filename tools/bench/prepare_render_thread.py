"""Build a disposable, pinned render experiment. No writes to the active game checkout."""

import argparse
from pathlib import Path
import subprocess

BASE = "f0cb2af0923af09c4ca5c84fc22927b9360b4fdf"
TRACE = "f75aa8ae0e1cbcee83ef43db0b45ab6dd4910ca7"
FILES = [
    "src/core/bench/bench_config.gd",
    "src/core/bench/bench_late_mark.gd",
    "src/core/bench/bench_late_mark.gd.uid",
    "src/core/bench/bench_report.gd",
    "src/core/bench/bench_run.gd",
    "src/core/draw_probe.gd",
    "src/core/draw_probe.gd.uid",
    "src/core/frame_history.gd",
    "tools/bench/scenarios/trace_raven_contact_still.json",
    "tools/bench/scenarios/trace_raven_contact_scroll.json",
    "tools/bench/windows/run.ps1",
]


def replace(path: Path, before: str, after: str) -> None:
    data = path.read_text(encoding="utf-8")
    if data.count(before) != 1:
        raise RuntimeError(f"missing or ambiguous anchor in {path}: {before!r}")
    path.write_bytes(data.replace(before, after).encode())


def instrument(out: Path) -> None:
    # Only the stand and timing hooks: don't overlay Claude's old landscape/SiegeView.
    ps = out / "tools/bench/windows/run.ps1"
    replace(ps, "# Extra game arguments (after --) for B only: one experiment switch (FRAME_TRACE.md).",
            """[ValidateSet('opengl3','opengl3_angle')][string]$RenderDriver = 'opengl3',
    [switch]$SyncDisplay,
    [switch]$NoReadback,
    # In this isolated stand only: ExtraB is a pair of engine arguments before --.""")
    replace(ps, "if ($NativeAssaultB -and $NativeDefenseB) {",
            """if ($BuildB -or $NativeAssaultB -or $NativeDefenseB) { throw 'One exe; C++ on both sides.' }
if ($ExtraB.Count -ne 2 -or $ExtraB[0] -cne '--render-thread' -or $ExtraB[1] -cnotin @('safe','separate')) {
    throw 'Pass -ExtraB as a two-element array: --render-thread and safe or separate.'
}
if ($NativeAssaultB -and $NativeDefenseB) {""")
    replace(ps, "if ($exeA -eq $exeB -and -not $strictNative) {",
            "if ($ExtraB[1] -eq 'safe') {")
    replace(ps, "    $arguments = @()", """    $threadMode = if ($label -eq 'A') { 'safe' } else { $ExtraB[1] }
    $arguments = @('--rendering-method','gl_compatibility','--rendering-driver',$RenderDriver,
        '--render-thread',$threadMode)
    "$label,$run,$threadMode,$RenderDriver,$SyncDisplay,$NoReadback" | Add-Content (Join-Path $Out 'render-modes.csv')""")
    replace(ps, "$defenseOptIn = if ($NativeDefenseB -and $label -eq 'B') { 1 } else { 0 }",
            "$defenseOptIn = 1")
    replace(ps, "if ($label -eq 'B') { $arguments += $ExtraB }",
            """if ($SyncDisplay) { $arguments += '--rt-vsync' }
    if ($NoReadback) { $arguments += '--rt-no-readback' }""")
    replace(ps, "    if ($step -lt $order.Count", """    if ($status -ne 'ok') { throw "Invalid run: $status" }
    $data = Get-Content -LiteralPath $result -Raw -Encoding UTF8 | ConvertFrom-Json
    $windows = @($data.segments | Where-Object { $_.kind -eq 'battle' })
    $m = $data.meta
    if (!$dllHash -or $data.status -ne 'ok' -or $m.debug_build -or $m.driver -ne $RenderDriver -or
        $m.main_is_render -ne ($threadMode -eq 'safe') -or $m.vsync -ne [int]$SyncDisplay.IsPresent -or
        $m.max_fps -ne 0 -or $m.window -ne '2560x1440' -or $windows.Count -ne 1 -or
        $windows[0].start_tick -ne 400 -or $windows[0].end_tick -ne 1300 -or
        $windows[0].sim_cpp_ticks -ne 900 -or $windows[0].sim_path -ne 'cpp' -or
        $windows[0].dropped_ticks -ne 0 -or $windows[0].ended_early -or
        !(Test-Path -LiteralPath (Join-Path $Out "raw\\$label-$run-trace.csv"))) {
        throw "Rejected $label-$run : engine mode, display, native ticks or trace mismatch."
    }
    $key = "$dllHash/$($windows[0].checksum)/$($windows[0].end_checksum)"
    if ($step -eq 1) { $firstKey = $key }
    elseif ($firstKey -ne $key) { throw 'Library or world checksum changed.' }
    if ($step -lt $order.Count""")
    gd = out / "src/core/bench/bench_run.gd"
    replace(gd, "options.frame_limit = GameOptions.FRAME_LIMITS.find(-1)  # unlimited, V-Sync off",
            """var sync := OS.get_cmdline_user_args().has("--rt-vsync")
\toptions.frame_limit = GameOptions.FRAME_LIMITS.find(0 if sync else -1)""")
    replace(gd, "DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)",
            """var sync := OS.get_cmdline_user_args().has("--rt-vsync")
\t\tvar mode := DisplayServer.VSYNC_ENABLED if sync else DisplayServer.VSYNC_DISABLED
\t\tDisplayServer.window_set_vsync_mode(mode)""")
    replace(gd, '_report.meta["vsync"] = DisplayServer.window_get_vsync_mode()',
            """_report.meta["vsync"] = DisplayServer.window_get_vsync_mode()
\t_report.meta["driver"] = RenderingServer.get_current_rendering_driver_name()
\t_report.meta["main_is_render"] = RenderingServer.is_on_render_thread()""")
    replace(gd, '_segment.notes["unix_end"] = snappedf(Time.get_unix_time_from_system(), 0.001)',
            """_segment.notes["unix_end"] = snappedf(Time.get_unix_time_from_system(), 0.001)
\t_segment.notes["end_checksum"] = str(world.checksum())""")
    # Count pre-to-pre cadence on both sides; never use deferred post callbacks as a clock.
    replace(gd, "RenderingServer.frame_post_draw.connect(_on_post_draw)",
            "RenderingServer.frame_pre_draw.connect(_on_pre_draw)")
    replace(gd, "## Frame intervals: from one finished drawing to the next.\nfunc _on_post_draw()",
            "## Submission cadence, not scanout or GPU time.\nfunc _on_pre_draw()")
    replace(gd, 'StartupTrace.mark("bench.first_post_draw")', 'StartupTrace.mark("bench.first_pre_draw")')
    hist = out / "src/core/frame_history.gd"
    replace(hist, "if valid:\n\t\trow[TraceColumn.TO_PRE] = _pre_draw - _stage_start",
            """if _stage_start <= _pre_draw and _pre_draw <= _last_usec + usec:
\t\trow[TraceColumn.TO_PRE] = _pre_draw - _stage_start
\tif valid and RenderingServer.is_on_render_thread():""")
    sandbox = out / "src/view/battle_sandbox.gd"
    replace(sandbox, "var _orders_given: int = 0", """var _orders_given: int = 0
var _rt_no_readback := OS.get_cmdline_user_args().has("--rt-no-readback")""")
    replace(sandbox, "\t\t_review.frame_history.observe_render(\n\t\t\tget_viewport().get_viewport_rid(), _ground.measured_viewport()\n\t\t)",
            """\t\tif not _rt_no_readback:
\t\t\t_review.frame_history.observe_render(
\t\t\t\tget_viewport().get_viewport_rid(), _ground.measured_viewport()
\t\t\t)""")
    session = out / "src/view/battle_session.gd"
    replace(session, "history.mark(FrameHistory.Stage.HELD if held else FrameHistory.Stage.FEEDBACK)",
            """if history.tracing:
\t\thistory.pose(_camera.get_screen_center_position(), _camera.zoom.x, _shown_alpha)
\thistory.mark(FrameHistory.Stage.HELD if held else FrameHistory.Stage.FEEDBACK)""")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("worktree", type=Path, help="New, absent directory outside the repository")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[2]
    out = args.worktree.resolve()
    if out.exists() or root in out.parents:
        parser.error("use a new path outside the repository")
    for sha in (BASE, TRACE):
        subprocess.run(["git", "cat-file", "-e", sha + "^{commit}"], cwd=root, check=True)
    subprocess.run(["git", "worktree", "add", "--detach", str(out), BASE], cwd=root, check=True)
    subprocess.run(["git", "restore", "--source=" + TRACE, "--worktree", "--", *FILES],
                   cwd=out, check=True)
    instrument(out)
    print(f"Benchmark checkout: {out} (detached, intentionally dirty; never merge this worktree)")


if __name__ == "__main__":
    main()
