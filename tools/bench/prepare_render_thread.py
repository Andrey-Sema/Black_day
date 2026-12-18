"""Build a disposable, pinned render experiment. No writes to the active game checkout."""

import argparse
from pathlib import Path
import subprocess

BASE = "1b5953c504d14d7c9714c6ef3205c7395410efa1"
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
    [ValidateSet('Off','CaptureOnly','Full')][string]$ViewportProbe = 'Off',
    [string]$ExpectedAdapter = 'RX\\s*9070\\s*XT',
    [switch]$DeepProbes,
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
    "$label,$run,$threadMode,$RenderDriver,$SyncDisplay,$ViewportProbe" | Add-Content (Join-Path $Out 'render-modes.csv')""")
    replace(ps, "$defenseOptIn = if ($NativeDefenseB -and $label -eq 'B') { 1 } else { 0 }",
            "$defenseOptIn = 1")
    replace(ps, "if ($label -eq 'B') { $arguments += $ExtraB }",
            """if ($SyncDisplay) { $arguments += '--rt-vsync' }
    $arguments += "--rt-vp=$($ViewportProbe.ToLowerInvariant())"
    if ($DeepProbes) { $arguments += '--rt-deep' }""")
    replace(ps, '    $log = Join-Path $Out "logs\\$label-$run.log"',
            """    $log = Join-Path $Out "logs\\$label-$run.log"
    $stdout = Join-Path $Out "logs\\$label-$run.stdout"
    $stderr = Join-Path $Out "logs\\$label-$run.stderr\"""")
    replace(ps, "-WorkingDirectory (Split-Path $build.exe) -PassThru",
            "-WorkingDirectory (Split-Path $build.exe) -RedirectStandardOutput $stdout -RedirectStandardError $stderr -PassThru")
    replace(ps, "    if ($step -lt $order.Count", """    if ($status -ne 'ok') { throw "Invalid run: $status" }
    $data = Get-Content -LiteralPath $result -Raw -Encoding UTF8 | ConvertFrom-Json
    $windows = @($data.segments | Where-Object { $_.kind -eq 'battle' })
    $m = $data.meta
    if (!$dllHash -or $data.status -ne 'ok' -or $m.debug_build -or $m.driver -ne $RenderDriver -or
        $m.main_is_render -ne ($threadMode -eq 'safe') -or $m.vsync -ne [int]$SyncDisplay.IsPresent -or
        $m.viewport_probe -ne $ViewportProbe.ToLowerInvariant() -or !$m.primary_fullscreen -or
        $m.frame_clock -ne 'pre_draw_submission' -or $m.deep_probes -ne $DeepProbes.IsPresent -or
        ($SyncDisplay -and [math]::Abs([double]$m.screen_refresh - 200) -gt 2) -or
        $m.max_fps -ne 0 -or $m.window -ne '2560x1440' -or $windows.Count -ne 1 -or
        $windows[0].start_tick -ne 400 -or $windows[0].end_tick -ne 1300 -or
        $windows[0].sim_cpp_ticks -ne 900 -or $windows[0].sim_path -ne 'cpp' -or
        $windows[0].dropped_ticks -ne 0 -or $windows[0].ended_early -or
        !(Test-Path -LiteralPath (Join-Path $Out "raw\\$label-$run-trace.csv"))) {
        throw "Rejected $label-$run : engine mode, display, native ticks or trace mismatch."
    }
    # Do not trust only the requested/OS-reported driver: Windows may fall back.
    $banner = @(Select-String -LiteralPath $stdout -Encoding UTF8 -Pattern 'OpenGL API .* - Compatibility - Using Device:' |
        ForEach-Object { $_.Line })
    if ($banner.Count -eq 0) {
        $banner = @(Select-String -LiteralPath $log -Encoding UTF8 -Pattern 'OpenGL API .* - Compatibility - Using Device:' |
            ForEach-Object { $_.Line })
    }
    if ($banner.Count -ne 1 -or $banner[0] -notmatch $ExpectedAdapter -or
        $banner[0] -match 'llvmpipe|softpipe|SwiftShader|Microsoft Basic Render|\\bWARP\\b') {
        throw "Invalid run ${label}-${run}: ambiguous, unexpected or software renderer."
    }
    $angle = ($banner[0] -match 'OpenGL ES') -and ($banner[0] -match '\\bANGLE\\b')
    if ($angle -ne ($RenderDriver -eq 'opengl3_angle') -or
        ($RenderDriver -eq 'opengl3' -and $banner[0] -match 'OpenGL ES|\\bANGLE\\b')) {
        throw "Invalid run ${label}-${run}: actual GL implementation differs from requested."
    }
    "$label,$run,$($banner[0])" | Add-Content (Join-Path $Out 'actual-renderer.txt')
    $pck = [IO.Path]::ChangeExtension($build.exe, '.pck')
    $pckHash = if (Test-Path -LiteralPath $pck -PathType Leaf) {
        (Get-FileHash -LiteralPath $pck -Algorithm SHA256).Hash.ToLower()
    } else { 'embedded' }
    $key = "$exeHash/$dllHash/$pckHash/$($windows[0].checksum)/$($windows[0].end_checksum)/$($m.screen_refresh)/$($banner[0])"
    if ($step -eq 1) { $firstKey = $key }
    elseif ($firstKey -ne $key) { throw 'Library or world checksum changed.' }
    if ($step -lt $order.Count""")
    replace(ps, "if ($strictNative -and -not $py) {",
            "if (-not $py) {")
    gd = out / "src/core/bench/bench_run.gd"
    replace(gd, """\t\tif config.fullscreen:
\t\t\twindow.mode = Window.MODE_FULLSCREEN
\t\telse:
\t\t\twindow.mode = Window.MODE_WINDOWED
\t\t\twindow.size = config.window""",
            """\t\twindow.current_screen = DisplayServer.get_primary_screen()
\t\twindow.mode = Window.MODE_FULLSCREEN""")
    replace(gd, "DrawProbe.enabled = true",
            'DrawProbe.enabled = OS.get_cmdline_user_args().has("--rt-deep")')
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
\t_report.meta["main_is_render"] = RenderingServer.is_on_render_thread()
\t_report.meta["frame_clock"] = "pre_draw_submission"
\t_report.meta["deep_probes"] = OS.get_cmdline_user_args().has("--rt-deep")
\tvar screen := DisplayServer.get_primary_screen()
\t_report.meta["screen_refresh"] = DisplayServer.screen_get_refresh_rate(screen)
\t_report.meta["primary_fullscreen"] = (
\t\tget_window().mode == Window.MODE_FULLSCREEN
\t\tand get_window().current_screen == screen
\t\tand get_window().size == DisplayServer.screen_get_size(screen)
\t)
\tvar viewport_probe := "full"
\tif OS.get_cmdline_user_args().has("--rt-vp=off"):
\t\tviewport_probe = "off"
\telif OS.get_cmdline_user_args().has("--rt-vp=captureonly"):
\t\tviewport_probe = "captureonly"
\t_report.meta["viewport_probe"] = viewport_probe""")
    replace(gd, '_segment.notes["unix_end"] = snappedf(Time.get_unix_time_from_system(), 0.001)',
            """_segment.notes["unix_end"] = snappedf(Time.get_unix_time_from_system(), 0.001)
\t_segment.notes["end_checksum"] = str(world.checksum())""")
    # Count pre-to-pre cadence on both sides; never use deferred post callbacks as a clock.
    replace(gd, "RenderingServer.frame_post_draw.connect(_on_post_draw)",
            "RenderingServer.frame_pre_draw.connect(_on_pre_draw)")
    replace(gd, "## Frame intervals: from one finished drawing to the next.\nfunc _on_post_draw()",
            "## Submission cadence, not scanout or GPU time.\nfunc _on_pre_draw()")
    replace(gd, 'StartupTrace.mark("bench.first_post_draw")', 'StartupTrace.mark("bench.first_pre_draw")')
    replace(gd, "\t_segment = BenchSegment.new(segment_name, kind, speed)",
            "\t_last_draw = -1\n\t_segment = BenchSegment.new(segment_name, kind, speed)")
    hist = out / "src/core/frame_history.gd"
    replace(hist, "if valid:\n\t\trow[TraceColumn.TO_PRE] = _pre_draw - _stage_start",
            """if _stage_start <= _pre_draw and _pre_draw <= _last_usec + usec:
\t\trow[TraceColumn.TO_PRE] = _pre_draw - _stage_start
\tif valid and RenderingServer.is_on_render_thread():""")
    replace(hist, "var _frame_calls: int = 0",
            """var _frame_calls: int = 0
## GLES3 counters are written by draw; not an atomic snapshot of the previous frame.
var _rt_counters := (
	RenderingServer.is_on_render_thread() and OS.get_cmdline_user_args().has("--rt-vp=full")
)""")
    replace(hist, "func observe(now_usec: int) -> void:",
            """func measured_draw_calls() -> int:
	if not _rt_counters:
		return -1
	return roundi(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))


func observe(now_usec: int) -> void:""")
    replace(hist,
            """row[TraceColumn.DRAW_CALLS] = roundi(
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
	)
	row[TraceColumn.OBJECTS] = roundi(
		Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)
	)
	row[TraceColumn.PRIMITIVES] = roundi(
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	)""",
            """if _rt_counters:
		row[TraceColumn.DRAW_CALLS] = measured_draw_calls()
		row[TraceColumn.OBJECTS] = roundi(
			Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)
		)
		row[TraceColumn.PRIMITIVES] = roundi(
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
		)""")
    replace(hist,
            """row[TraceColumn.TEXTURE_MEMORY] = roundi(
		Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED)
	)
	row[TraceColumn.BUFFER_MEMORY] = roundi(
		Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED)
	)""",
            """if _rt_counters:
		row[TraceColumn.TEXTURE_MEMORY] = roundi(
			Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED)
		)
		row[TraceColumn.BUFFER_MEMORY] = roundi(
			Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED)
		)""")
    sandbox = out / "src/view/battle_sandbox.gd"
    replace(sandbox, "var _orders_given: int = 0", """var _orders_given: int = 0
var _rt_no_capture := OS.get_cmdline_user_args().has("--rt-vp=off")
var _rt_no_readback := _rt_no_capture or OS.get_cmdline_user_args().has("--rt-vp=captureonly")""")
    replace(sandbox,
            "\t\tRenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)",
            """\t\tif not _rt_no_capture:
\t\t\tRenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)""")
    ground = out / "src/view/art/stonewatch_ground.gd"
    replace(ground,
            '\t\t\tif DisplayServer.get_name() != "headless":\n\t\t\t\tRenderingServer.viewport_set_measure_render_time',
            """\t\t\tif (
\t\t\t\tDisplayServer.get_name() != "headless"
\t\t\t\tand not OS.get_cmdline_user_args().has("--rt-vp=off")
\t\t\t):
\t\t\t\tRenderingServer.viewport_set_measure_render_time""")
    replace(sandbox, "\t\t_review.frame_history.observe_render(\n\t\t\tget_viewport().get_viewport_rid(), _ground.measured_viewport()\n\t\t)",
            """\t\tif not _rt_no_readback:
\t\t\t_review.frame_history.observe_render(
\t\t\t\tget_viewport().get_viewport_rid(), _ground.measured_viewport()
\t\t\t)""")
    session = out / "src/view/battle_session.gd"
    replace(session,
            "var calls := roundi(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))",
            "var calls := history.measured_draw_calls()")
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
