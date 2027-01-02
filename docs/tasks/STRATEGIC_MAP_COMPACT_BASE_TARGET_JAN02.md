# Direct base action in compact strategic map

Actual Windows 390×740 raw `arrival-map-intel.png` (0.42.14,
187b2ce48322 candidate) showed the direct «База дружины» button as a nearly
unreadable line between reached-destination summary and evacuation report.
The report's separate CTA and scout button text were usable. The direct
base button was manually sized in logical units, outside chart metadata,
so compact canvas projection reduced the 50px target and 19px text.

Apply the existing chart target/font projection to the direct base button
only when layout is compact. On return to desktop remove the two chart
metadata tags and restore exact original minimum size and font. No new
action/state changes, no global scale or overlay changes. Scout icon polish
is out of scope because it does not compromise the control target.

Independent regression in the actual signed native arrival-report test
(40a37e1 ABI100): after returning to the map, scroll the direct base into
view and measure actual projected controls. Compact touch events open the
real current base and return; report is not reopened, no purchase or
campaign write. Arrival CTA stays inside window, separate from direct base;
route summary and signed bytes remain identical.

| Output | Old target / font px | New target / font px |
|---|---:|---:|
|1920×1080 desktop|50.00 / 19.00|50.00 / 19.00|
|1280×720 desktop|33.33 / 12.67|33.33 / 12.67|
|740×380 compact|17.59 / 6.69|44.33 / 14.07|
|390×740 compact|10.16 / 3.86|44.08 / 14.02|
|1920×1080 after compact|50.00 / 19.00|50.00 / 19.00|

Old test fails the four new compact-size/font assertions; all other old
report assertions still pass. Fixed test passes real signed arrival,
direct map action, scroll and return. This is headless geometry/interaction
for the new patch; post-change Windows capture remains to be verified.

Verification: `tools/run_tests.sh --jobs=1 --require-native --filter=test_strategic_arrival_report,test_strategic_map_shell,test_strategic_map_approach_shelf,test_strategic_map_clock_priority`
18 passed, 0 failed in15.82s (exit0). `tools/lint.sh --jobs=1`: 1401 files clean.
