# Save scaling on #440 — research only, no production patch

Frozen current strategic source from `1696bda52b8557b0516b4c3ff5756108dd096bfb`, tree `850dce4a8f45c0d747e44318d115710ee34ba714`; Godot 4.7.2 Linux headless, native HMAC, shared host. Off-tree test on isolated QA copies only. Real authored goal t7080, expanded chapter, genuine prior combined Linux native journey, no pending operation and historic last request. Original and copied signed 15,045-byte file remained byte-for-byte unchanged (SHA `7655d09b5d86c0969ab6d121806b2ba5a226a6b9c6bd005e2742570bbb8f985f`). Dense controlled valid 1,043,279B P7-size fixture: 522 nodes, 34 armies, 32 long routes, 45% narrative caps; not an authored journey or device measurement. No repeat of prior 2.65MB heavy workload.

**Assay:** reuse the exact canonical JSON text already serialized for HMAC when composing the envelope; retain raw typed validation, canonical parse, native signature, bounds, full cold decode, old signed transition replay, checked atomic write and recovery. Original vs prototype: 14/14 edge envelope bytes/key-order/size-limit parity, 13/13 valid arbitrary edge HMAC cold verifies, one deliberately unsupported mixed extreme-float/near-2^53 edge rejected by **both identical old and new envelopes**. Not a user save issue. Separate edge parity process exit0; first real profiling process exit1 only because initial arbitrary-edge assertion expected all to verify, no transaction failures. Malformed signature, wrong scope and raw StringName normalization continue rejected. Every real 10 shipping + 10 A + 10 C signed one-minute transaction gave the same official SHA `d5f05b7ba5962ba1213e6a05d8173a5563f3ab17ed0c3ac7997a86332061182b`, verified cold and recovered. Dense shipping + 2 A + 2 C identical official SHA `611a359aa77cbb6e52b19a538b7003e165e989f9af7f1e98d8a4d78b9384bba1`, exit0. No changed state semantics/security.

| Phase (ms) | Old p50 → reuse p50 | Old p95 → reuse p95 | n each |
|---|---:|---:|---:|
| Real pure signing | 3.344→2.615 | 3.819→2.963 | 20 |
| Real signing within transaction | 3.672→2.953 | 4.317→3.565 | 10 |
| Real whole instrumented transaction | 54.918→52.371 | 67.567→177.032 | 10 |
| Dense pure signing | 138.781→113.596 | 144.650→251.928 | 4 |
| Dense signing within transaction | 136.174→140.695 | 138.898→166.381 | 2 |
| Dense whole instrumented transaction | 2298.490→1957.546 | 2341.045→2000.395 | 2 |

Shipping uninstrumented real p50 56.528ms/p95 85.733 (n10); dense single 2228.576ms (no distribution). Pure signing loses ~0.73ms on real state, ~25ms on dense. Real apparent total gain ~4.6%, dense apparent gain dominated by **unchanged** signed transition replay (1090→739ms under variable scheduling), not isolated optimization; inside dense transaction signing was not faster. n2/n4 p95 effectively maxima, no stable whole-transaction gain or device/FPS claim. **Do not ship** canonical-envelope change for this evidence.

| Unmodified old phase p50 ms | Real authored | Dense controlled |
|---|---:|---:|
| Old signed decode + transition replay | **16.944** | **1089.818** |
| Candidate cold signed decode | 8.384 | 391.361 |
| Candidate creation/validated copy | 7.542 | 338.517 |
| Raw full typed write/check | 6.957 | 314.033 |
| Sign/canonical/envelope | 3.672 | 136.174 |
| Postcommit generation-safe recovery | 9.681 | 0.029 |
| Checked atomic write | 1.092 | 22.450 |

**Prioritized roadmap (extends P7):** the dominant cost is full old signed transition replay/reconstruction, not file write or native combat. Carefully prototype immutable owned route/map identities and validated route plans separate from mutable calendar/progress/contact; same-day actions only modify detached explicitly validated blocks. Bind exact graph/path identity and validate on plan changes/cold read; dawn/resource/roster/scout/contact/operation receipts and active generation use their full actual validation or fallback. Preserve non-aliasing raw checks, independent full old V8 oracle, signature and signed receipt/escrow/treasury conservation. Only after differential/adversarial/process-kill tests consider bounded signed intent journal; P7's prior immutable prototype still missed 50ms dense. Historic last request adds ordinary postcommit recovery in real state; study separately with exact durable generation binding/race proof, never remove cold recovery or assume identity from a mutable object. No source, API, version, signature, format or recovery changes; no further runs.

Detailed `REPORT.md`, exact measurements `results.json` SHA `77ecba685d462541952693bef12daaa94d0c42ef57a8933d53959fb9b0e1b1af`; diagnostic logs remain off-repository (no raw signed profile or user save shared).
