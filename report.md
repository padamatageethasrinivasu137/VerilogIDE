# VerilogIDE — development report

## Current handoff

**2026-12-28 · main · version 1.1 (20261228.3)**

[Session 048](#session-048) covers the current local installation and test results.
See [testing](TESTING.md), [checklist](checklist.md), [defects](problems.md)
and [plan](plan.md). Public distribution and owner acceptance remain open.
Earlier sessions describe their respective revisions.

## Session 000 — planning and source baseline

**Scope:** Owner requested four governance files directly on main before implementation. No source changes, package changes, FPGA work, branch creation or release work authorized in this session.

**Repository evidence:** GitHub main HEAD was independently fetched and matched 840a338 (owner's integrated Mac changes; previous revision 7ed9def8). Root tree checked for existing governance files; none of the four existed. Selected current source files re-inspected: .gitignore, Scripts/verify_samples.sh, AppState.swift, AppState+Run.swift, WorkspaceViews.swift, TerminalView.swift and SimulationManager.swift. Confirmed sample path mismatch, force-close/save failure risks, active PlainTextEditor and literal newline bug, limited terminal renderer, save-before-run failure propagation gap and cancellation reset. Prior audit findings about other subsystems are tracked as OPEN or VERIFY, not as completed tests.

**Preserve from local integration:** Directory watchers and expansion persistence, improved file operations and path validation, editor focus, terminal shortcuts, project/testbench selection, waveform and cleanup improvements. Do not redo or discard these without specific evidence. The owner excluded local backups and changed sample history from their source commit.

**Design decision:** Treat the supplied mockup as the required visual target. Native unified toolbar, full-height Explorer, upper-right tabbed editor, lower-right four-tab panel and full-width status bar. Approximate palette/proportions and acceptance instructions are in plan.md. The original chat image is not embedded in the repository; the textual contract and wireframe record its visible requirements. Actual screenshot comparison with the owner is required before release. Dark reference is primary; retain light/system accessibility. FPGA is isolated, not deleted. Native waveform plotting deferred; VCD inspection and GTKWave required. Evaluate SwiftTerm; no dependency selected or installed yet.

### Verification record

| Check | Result |
|---|---|
| GitHub main HEAD | Verified 840a338 |
| Governance filenames absent at baseline | Verified |
| Selected baseline source inspection | Completed (static only) |
| macOS Xcode build | Not run |
| Swift core tests | Not run |
| Icarus sample/integration tests | Not run |
| Native GUI/PTY/GTKWave acceptance | Not run |
| Release readiness | Not established |

No application task marked complete merely from planning. The only checked baseline item is the verified source commit. Existing local code is not considered a passed acceptance test. No runtime claims made.

### Session outcome

Prepared the four coordinated governance files for a documentation-only commit on main. The Git commit containing this report identifies the planning checkpoint; use its actual SHA when starting P00. Implementation starts only after the owner requests it.

## Session log template (append after each implementation session)

### Session NNN — date / phase / task IDs

- Branch, starting SHA, implementation commit(s), ending SHA or PR:
- Scope and exact tasks attempted:
- Files changed and rationale:
- Defects reproduced, resolved or newly discovered:
- Verification environment (macOS/Linux, architecture, Xcode/Swift, tool versions):
- Commands and actual outputs (pass/fail/blocked/skipped; link CI run or log):
- Native visual/runtime evidence and owner review, if applicable:
- Checklist updates and remaining blockers:
- Risks/decisions/deviations needing owner approval:
- Next unblocked task and phase gate status:

Append, do not erase previous session evidence. Keep this current handoff accurate. Record blocked checks honestly; no invented tests, commits, release or background execution claims.

## Session 001 — 2026-12-13 / P00 / BASE-02,03,04,05,06 and SCOPE-01/02

- Starting main SHA: e031a37660a7d4fe5add773edb2e4c86b25fee8b. Owner explicitly authorized direct commits to main and manual Mac verification after pull; plan/checklist updated for this branch decision.
- Restored missing ignore entries and backup patterns; tracked sample history unchanged. Corrected mux2 fixture path, replaced backup/delete/restore of user waveform files with isolated temporary fixture copies. Added complete macOS verification command with Debug build and tool version logging.
- Removed active FPGA menu, toolbar, welcome/palette entries, status part display and FPGA panel/sheet routes; retained dormant legacy source code. Tool discovery restricted to simulation tools, stopped loading FPGA configuration/reports during workspace refresh. Primary panel tabs now Terminal, Problems, Simulation, Signals; output/history/search available in menu. Clean button/menu/palette share simulation cleaner; busy and root-alias guard added, ownership risks remain open for P05.
- Verification: fetched exact starting sources and performed guarded source edits and static review. No native build or actual Icarus tests executed in this connector session (Linux host, no Xcode/Icarus, direct GitHub network unavailable). GitHub publication is not a build. CI configuration to be added separately if permitted; BASE-06 remains unchecked.
- Mac instructions: git pull --ff-only origin main; Scripts/test_all.sh; open VerilogIDE.xcodeproj and run Debug. Verify startup, toolchain manager shows only simulation tools, menu/palette and bottom panel scope, open an existing project, Run and Stop, and no FPGA settings appear. Avoid Clean on valuable projects until ownership fixes. Send errors/output and screenshots. No phase acceptance or release claimed.

### Session 001 verification addendum

- Source checkpoint [85acf50](https://github.com/padamatageethasrinivasu137/VerilogIDE/commit/85acf505122c6f7db48ba47813dd0f1837ad4dde); macOS CI workflow [60085aa](https://github.com/padamatageethasrinivasu137/VerilogIDE/commit/60085aa870838623308a10e575a7fcb78ffcea0f). GitHub push run observed in progress; no conclusion at time of reporting. Workflow runs on macos-15, installs Icarus and invokes Scripts/test_all.sh. Follow [Actions](https://github.com/padamatageethasrinivasu137/VerilogIDE/actions).
- Local Linux Swift 6.2.1: all six changed Swift files at 85acf50 passed swiftc -frontend -parse, and their Git blob hashes matched published sources. This is syntax verification, not a macOS build. Follow-up history isolation changes in this documentation/addendum checkpoint require native verification.
- Both changed shell scripts matched published Git blob hashes and passed bash -n. Missing Icarus guard and non-macOS full-verification guard returned exit 2 as expected. With mock iverilog/vvp (not real HDL simulation), all six sample script branches passed, and before/after SHA-256 manifests of sample files including a preexisting waveform were identical. Actual Icarus execution remains pending.
- Follow-up scope fix: history lists simulation records only, Clear requires explicit confirmation and removes only simulation records for the active HDL project; legacy FPGA records and unreadable history are preserved. Native tests pending. P00 acceptance remains pending; next is owner Mac verification then P01.

## Session 002 — 2026-12-13 / P00 blocking simulation hotfix / SIM-106

- Starting main: 8493bb2acb5473085d4ece8414fe341ba49ac782. Owner reported testbench not detected; exact HDL layout and error dialog not yet supplied. Addressed reproducible source-level failure modes; no claim that the owner's exact case is resolved until retest.
- SourceIndex.projectRoot now respects the most specific open workspace and finds conventional sibling source/test folders, including nested sources and case/spacing variants, for direct-open files without a workspace. Transitive instantiation traversal supports tests targeting a parent design. Detector recognizes portless standalone stimulus and excludes named port-bearing design modules. UI shows an explicit chooser when no automatic match exists, permits standalone testbench runs, surfaces indexed root/counts and retains selected file/design through missing-dump choices. No FPGA or unrelated feature changes.
- Verification: compiled a standalone Swift 6.2.1 Linux harness using the unchanged baseline VerilogParser/Testbench/Utilities blobs and the same core edits. Assertions passed for three project-root cases, exact candidates, transitive and unrelated module checks, and dependency file count. Added equivalent XCTest regression to package; complete package, actual Icarus, AppKit chooser and exact owner's project remain pending. No native build claimed.
- Next: pull main on Mac, run Scripts/test_all.sh, open enclosing HDL folder, run from source and testbench tabs, select candidate if needed. If still failing, obtain exact error, project layout and relevant module declarations. P00 still awaiting acceptance; do not advance phase gates.

## Session 003 — 2026-12-13 / P00 GTKWave launch blocker / WAVE-102

- Owner Mac evidence: mux2_tb compiled in 0.02 s, vvp finished at 165000 ps, VCD contained seven signals and 959 bytes, total simulation 0.09 s. This verifies the reported mux2 detection/compile/run path; other cases remain unchecked. Owner reports no GTKWave window despite two success logs.
- Found invalid single-dash long option -rcfile, discarded stderr/stdout, unconditional success after 300 ms and overlapping launches that could terminate a previous viewer. Replaced flags with documented -f/-a/-r (GTKWave man page: https://gtkwave.github.io/gtkwave/man/gtkwave.1.html), used absolute paths and waveform cwd, new app instance for explicit bundle launch, bounded startup output capture, nonzero/signal exit reporting, honest launch/handoff wording, single in-flight UI launch and error dialog. No existing viewer is terminated. GUI visibility still cannot be established by exit status alone; installed GTKWave build or wrapper may have independent issues. VCD remains intact.
- Added fake-launcher XCTest for flags, working directory with spaces, failure diagnostics and zero-exit handoff. Static review only in this session; XCTest, macOS GUI and actual GTKWave remain unverified. Retest on owner Mac before phase acceptance. No FPGA changes.

## Session 004 — 2026-12-13 / P00 owner retest and CI correction

- Owner evidence after GTKWave hotfix a189bdc: mux2_tb compiled in 0.02 s, simulation completed in 0.08 s, VCD seven declarations/959 bytes, GTKWave started. Screenshot confirms actual waveform window, clk, sel, a[1:0] and y in order; full range 0–165 ns. Reported SIM-106 and WAVE-102 symptoms resolved for this example. No claim of assertion-based functional HDL verification or all project layouts.
- Independently checked [macOS CI run 49076055356](https://github.com/padamatageethasrinivasu137/VerilogIDE/actions/runs/49076055356): 14 XCTest cases, 12 passed, two failed with three assertions (projectRoot expected parent but returned nested source; launcher failure expected status 7/diagnostic). Sample and native build steps did not run because the script stopped on test failure. Path alias mismatch is a plausible explanation, not confirmed by the original logs.
- Applied canonical containment comparisons in project root inference while preserving returned URL spelling, physical workspace boundary stop, file identity checks in the launcher fixture and better diagnostics; added symlink project fixture. Follow-up CI pending. No source changes to actual waveform rendering/launch in this checkpoint.
- Next: confirm CI and remaining P00 acceptance (scope, tool list, sample suite); P01 document/filesystem safety follows. No need to reinstall merely for documentation; source correction is included for the next pull/build.

## Session 005 — 2026-12-13 / P00 / WAVE-103

- Owner requests one waveform window for the same VCD even when launched from different source/testbench tabs while a viewer is in the background. Retain existing VCD location; simulation can regenerate it. No filename-only deduplication or global kill.
- Replaced single Process storage with canonical VCD path registry and per-path launch reservation. GTKWave periodic script (-R/-P; official manual https://gtkwave.github.io/gtkwave/man/gtkwave.1.html) consumes an opaque request token in a private temporary control directory, calls reLoadFile/presentWindow and acknowledges success. No shell injection or evaluation of request contents. Reuse live processes and fresh script heartbeat; avoid duplicates for uncertain handoff, report manual reload if not acknowledged. Direct bundle executable preferred; stale confirmed viewers can be reopened. Different VCDs independent. Scope is current IDE session; preexisting unmanaged windows are not discovered. Unsupported Tcl or unconfirmed detached launcher may need manual reload/IDE restart; exact GTKWave compatibility pending.
- Added XCTest for same-path replacement, symlink aliases, detached launcher duplicate prevention and different VCD paths. Static source review; no native build, actual GUI reload or CI test result established in this session. Manual acceptance: close old duplicate GTKWave windows once, build latest IDE, run mux2.v, switch to mux2_tb.v and run with viewer still open/backgrounded, confirm one window and refreshed time range after changing stimulus; close viewer and rerun; check other VCD independent. WAVE-04 remains unchecked.

## Session 006 — 2026-12-13 / WAVE-104 foreground activation

- Owner log confirms existing viewer retained, simulation completed, but GTKWave remained in background and reload was not acknowledged. Duplicate prevention works for reported run; foreground and reload still incomplete.
- Independently fetched macOS CI run 49076558562 at 02891c4: conclusion success. This confirms the automated workflow at that revision, not GTKWave GUI focus.
- Native AppKit activation added in the application layer using NSRunningApplication, NSApp.yieldActivation(to:) (macOS 14+) and activate(options: []). It attempts focus immediately before waiting on optional reload; target is a live managed GTKWave process or a uniquely identified full-VCD window. Fresh script heartbeat includes the actual PID. No AppleScript, accessibility prompt, process killing or new window for activation. Window-title metadata may be unavailable on macOS; app-level activation does not guarantee a minimized window is restored or a particular window in a multi-window app becomes key. Presentation is independent of Tcl reload success, and actual Tcl reload errors are recorded if available.
- Added stale launcher PID regression assertions; source edits reviewed, new CI/native foreground test pending. Existing GTKWave executable/version may not support Tcl periodic scripting; reload still honestly reported unacknowledged. User retest: close old viewer once, pull/build, run mux2.v, bring IDE forward, run mux2_tb.v; confirm same GTKWave window comes to front and note reload diagnostic. No phase gate advanced.

## Session 007 — 2026-12-13 / WAVE-105 zoom and P00 evidence

- Owner confirms foreground activation now works, screenshot demonstrates desired 0–165 ns full-range vs current few-ps zoom. Source inspection of GTKWave upstream issue #526 and commit 8c2107b confirms a real initial zoom-fit layout bug; installed version unknown. Generated GTKW now includes explicit base-2 zoom derived from VCD duration, timescale multiplier and a conservative 900-point pane estimate; RC still enables initial fit and sets zoom base. Best-effort Tcl range fit after successful reload, which remains unsupported/unacknowledged on owner build. No new viewer or process termination introduced.
- Added core regression for zoom math and emitted save file. CI run 49076808045 at 0b68c78 reported success; earlier 49076558562 also passed. These verify core/sample/native Debug build workflow, not actual GTKWave GUI. Marked BASE-04/05/06 verified at prior checkpoint. Scope/manual P00 acceptance remains open. Owner authorized continuing independent P01–P03 work while manual gates pending. New zoom test and UI retest pending.

## Session 008 — 2026-12-13 / P01 document and filesystem safety checkpoint

- Added testable DocumentSafety core guardrails: bounded regular text reads, control-character rejection, byte-baseline external-change check, symlink save refusal, atomic ordinary writes, canonical containment and filename validation. Save/Save All now return success; failed save blocks close and simulation. Dirty project close and application quit prompt Save/Cancel/Discard; explicit Save As creates a new UTF-8 copy without overwriting and Reload requires discard confirmation. Clean files reload on watcher refresh; dirty conflicts are indicated on tabs. Editor updates are synchronous. Last-window behavior and concurrent external-write race remain verification/design work.
- Added arbitrary text/header creation, explicit copy import and external drag copy rather than moving external originals. Guarded destructive workspace operations and root moves/deletes; existing multi-item operations preserved. Added regression for external modification, symlink, binary and path validation. Clipboard, full filesystem service, lazy tree and remaining UI acceptance still pending. No phase gate marked complete; new CI/native tests pending.

## Session 009 — 2026-12-13 / P02 production editor checkpoint

- Preserved the existing working NSTextView creation and editing shortcuts, moved the live wrapper into CodeEditor.swift, removed the obsolete unused wrapper and uncompiled duplicate find file (the active Models copy is retained). Attached existing line ruler, added a UTF-16/CRLF line map and fixed literal-newline and search/diagnostic navigation. Retained per-document mounted views with independent undo managers; hidden editors are noninteractive and focus only on activation. Added live cursor/encoding/language status, active-tab top accent, optional horizontal scrolling, HDL-only highlighting and Ctrl-Space keyword completion. Added core regression for line mapping. Bracket matching/module completion and full native acceptance remain pending; retaining all open tab views uses more memory and needs stress testing. No full phase acceptance; CI pending.

## Session 010 — 2026-12-13 / P03 native terminal implementation checkpoint

- Evaluated SwiftTerm v1.99.6 and v1.10.1. Chose v1.10.1 pinned to 5c83a9d214e7354697624c11deb4e488bdcfabad for Swift 5.9 package compatibility and lower dependency/build-plugin complexity. Native AppKit terminal renderer and emulator adopted; existing SwiftUI tab/split management retained. MIT license included in app resources. Xcode initial package resolution needs network; no validation bypass. Source: https://github.com/migueldeicaza/SwiftTerm/tree/5c83a9d214e7354697624c11deb4e488bdcfabad.
- Host retains ownership of forkpty, nonblocking DispatchIO stream, bounded input, per-session terminal instance, child-exit monitor/waitpid, guarded SIGHUP/SIGKILL and explicit app quit cleanup. No use of older SwiftTerm LocalProcess lifecycle. Native view handles VT sequences, ANSI, selection, input, find, scrollback; 10,000-line history configured. OSC clipboard/link callbacks denied by default. Focus and pane behavior need real Mac verification. Added dependency license and README note. CI pending; this is implementation, not proof of complete terminal operation.
- Earlier CI runs 49077165835 (zoom) and 49077310307 (P01) independently reported success. P02 CI 49077452662 was in progress at last check. No phase acceptance gates advanced. Owner should test zoom, dirty close/conflicts, line-number/tab-state editor, then terminal zsh/Python/vim/top and split pane cleanup. Remaining work includes filesystem clipboard/case rename/tree laziness, editor bracket matching and regression coverage, terminal real lifecycle/stress verification, waveform auto-reload and P04 onward. 


## Session 011 — 2026-12-13 / P02 rendering regression investigation

- Owner reports code disappears when line numbers are visible. Screenshot shows gutter 1–10 and a live cursor status, but cannot prove why glyphs are missing. Prior source-only CI did not exercise native rendering. CI run 49077761844 at cd6b3af independently checked: success.
- Added separate Diagnostics > Editor Rendering Lab window. Eight independent scratch-text experiments: default factory, empty ruler, actual ruler, syntax-only, ruler + syntax, explicit TextKit 1 baseline, explicit TextKit 1 ruler, explicit TextKit 1 both. Each run creates a new view and records factory/configuration/ruler/highlight/settled geometry, engine, text length, visibility, colors and container state. Normal snapshots avoid legacy layoutManager access; optional legacy glyph inspection explicitly forces layout only after recording visual result. Copy report includes manual visible/blank observations. No production editor changes or project file I/O.
- Owner steps: pull/build latest, open Diagnostics > Editor Rendering Lab, run E01–E08 sequentially, record visible/blank after each settles, copy report and provide screenshots of first failing and closest passing case. If all isolated trials pass, extend test to production find rendering and multiple tab compositing. No root cause/fix or native test pass claimed; new build CI pending. ED-105 and ED-11 remain open. Do not advance editor acceptance until regression resolved.

## Session 012 — 2026-12-13 / FS-104 confirmed runtime warning

- Owner captured LLDB backtrace with no source tab open, clicking src. Frame 16 identifies AppState.selection.setter; Combine frames 9–15 publish during OutlineListCoordinator selection binding write (frames 28–37). Confirmed direct sidebar binding is responsible for this specific warning, not editor rendering or terminal. AppIntents linkd errors are separate and not implicated by the captured stack.
- Changed only the selection boundary: custom Binding queues publication outside the current view update, coalesces via request sequence, rejects stale writes after programmatic selection changes, validates file/workspace membership, and ignores superseded deferred open events. No blanket async changes to text edits, no ruler or rendering lab edits. Static review only; new CI and owner breakpoint retest pending. FS-104 remains VERIFY and ED-105 remains OPEN.
- Retest with runtime breakpoint enabled: open app, click/expand src, select nested files, switch quickly, rename/delete only scratch fixtures and confirm correct selection. If another runtime warning stops, capture a fresh bt. Run E01–E08 rendering lab after sidebar retest, send visibility and report. Do not infer blank-editor cause from this stack.

## Session 013 — 2026-12-13 / ED-105 isolation and candidate gutter

- Owner screenshots and prior logs establish E01 visible, E02 partial (48-point ruler overlaps text), E03 blank, E04 visible with syntax colors, E05 blank, E06 explicit TextKit 1 visible, E07/E08 blank. This isolates the custom ruler interaction from engine transition and syntax colors. Logs for E01–E03 retain 149 characters, positive settled clip dimensions and unchanged clip width despite ruler. E04–E08 results are visual observations; right-hand report in screenshots still shows earlier E03 log. Exact low-level cause (draw callback fill/clipping versus other ruler behavior) remains unproven.
- Added E09/E10 to scratch lab only: separate AppKit sibling gutter with explicit 48-point layout reservation, clipped painting, actual TextKit 1 line fragments, conversion of fragment positions to gutter coordinates and redraw on scrolling, resizing and text edits. E10 adds the existing syntax-color path. Geometry reports include sibling overlap. Old experiments and production editor preserved. No native runtime verification performed; owner tests E09/E10 and edits/resizes/scrolls scratch text before production integration. CI pending.

## Session 014 — 2026-12-13 / ED-105 production gutter integration

- Owner confirms E09 and E10 work. Screenshots show non-overlapping line numbers and text, new lines numbered through 14 in E09, initial syntax colors in E10 and edited text visible. No evidence yet for scrolling, wrapping, resizing or live recoloring; scratch lab only highlights once. Prior E01–E08 establish ruler-associated failure independent of TextKit transition and syntax coloring.
- Promoted the tested gutter and host implementation into CodeEditor.swift; E09/E10 now share the production classes, no duplicated candidate. Production uses explicit TextKit 1 from initialization and a separate clipped 48-point sibling gutter, with actual visual line fragments and existing notifications. Programmatic document replacement explicitly invalidates the line map; native edit notification handles normal typing. Preserved native editing, synchronous text binding, independent undo, find/replace, cursor and tab management, font/wrap settings and scheduled syntax highlighting. Historical NSRulerView remains only in failing lab experiments. No filesystem or terminal changes.
- Guarded source inspection confirms no production verticalRulerView references remain. New build/CI and owner production visual regression pending. Do not close ED-105 or P02 gate yet. Test actual mux2.v/andgate.v, typing, undo, save, tab switching, scroll/resize, wrap, font zoom, diagnostic navigation and runtime breakpoint. All other phase gaps remain open.

## Session 015 — 2026-12-13 / TERM-105 delegate actor isolation

- Owner reported Xcode warning at TerminalView.swift:12:57. Inspected pinned SwiftTerm 5c83a9d TerminalViewDelegate protocol and Mac/Apple view call sites; delegate requirements are nonisolated and app terminal state is @MainActor. Main app still configured for Swift 5 language mode, so this warning is a future Swift 6 error.
- Kept PTYSession @MainActor and implemented explicit nonisolated witnesses. A small value-only bridge executes synchronously on the main thread using MainActor.assumeIsolated, otherwise dispatches to main with weak session lifetime. Send/resize/bell are routed through it; resize and bell reject closed/exited sessions. No AppKit source object captured, no broad @preconcurrency or unsafe Sendable suppression, no compiler-mode change. Normal input order and synchronous write-queue submission preserved; clipboard/link callbacks remain no-ops.
- Validation: standalone Linux Swift 6.2.1 probe of the same bridge and representative delegate protocol compiled with -swift-version 6 -strict-concurrency=complete -warnings-as-errors and ran assertions for synchronous main callbacks, ordered input, resize/bell and background handoff. This is not a full macOS build or SwiftTerm integration test. New CI/native warning and interactive terminal retest pending. No editor or simulation changes.

## Session 016 — 2026-12-13 / UI-106 shared bottom panel layout

- Owner screenshot confirms production independent gutter displays source, line numbers (including wrapped logical line), syntax colors and successful mux2 simulation. Reported bottom status covering last output line, excess blank area and inconsistent divider size across tabs. Existing VSplitView had only min/ideal sizes and safeAreaInset status; exact AppKit clipping mechanism not yet measured.
- Replaced detail split sizing with one explicit, bounded WorkspacePanelLayout policy, persisted preferred height, stable tab-independent viewport, drag/double-click reset and accessibility adjustment. Temporary window shrink clamps without overwriting stored preference. Status bar is a fixed 24-point normal sibling, not an inset over native content. Uniform 32-point tab/toolbar rows, blue active underline, horizontally scrollable overflow, compact empty states and bounded content. Log bottom anchor follows newly appended output and on entry; terminal sessions remain owned by existing manager. No changes to process/simulation/editor engine.
- Added core tests for bounds, collapse and restore, tiny windows and invalid preferences. Static source review; native CI and owner visual tests pending. Verify all seven panel tabs, long logs, collapse/reopen, resizing and terminal split panes, and final log line above status. ED-105 visible rendering confirmed but full P02 acceptance remains open. No FPGA expansion.

## Session 017 — 2026-12-13 / FS-105 keyboard dialog publication

- Owner runtime breakpoint screenshot shows AppState.sheet.setter, promptRename at line 579 and SidebarView keyboard closure. Source confirms Return handler directly presents a sheet during SwiftUI event processing; Command-Delete similarly invokes confirmDelete directly. This is a distinct publication boundary from FS-104 selection. System linkd, task port, ViewBridge and GlassEffectWindow logs are not implicated by this captured stack.
- Added requestSidebarFileAction at AppState boundary, deferring only dialog requests to main queue; captured standardized URL, selection revision and latest selection request, revalidate workspace membership/non-root, existence and absence of another sheet/alert/palette. Both keyboard handlers use this method. No changes to context menu actions, actual rename/move/delete confirmation, editor text synchronization or terminal. Static source review only; native CI and owner runtime issue breakpoint test pending. Test Return, rename/cancel, Cmd-Delete/cancel and Cmd-Option-Delete/cancel on scratch file; rapid selection should never present stale request. Do not mark P01 accepted.

## Session 018 — 2026-12-13 / FS-106 stale explorer after rename

- Owner screenshots confirm the file tab changes immediately from mux2.v to mux3.v, status reports Moved mux3.v, but explorer retains mux2.v until reopened. HDL declaration remains module mux2, as expected for filename-only rename. Reviewed move/remap/refresh path: filesystem operation succeeds, root snapshot reloads; old nodes use path-only equality and nested DisclosureGroups. Exact SwiftUI cache behavior not independently proven.
- Moved snapshot loading into testable immutable WorkspaceFileNode core model; structural equality includes descendants. Flattened expanded rows into the native List with stable path tags and explicit chevron buttons. Expansion remains model-owned and is remapped by existing rename logic; no list-wide ID resets. Refresh publishes only changed snapshots, invalidates stale queued selection requests, avoids redundant selection/expansion publication and does not remap unrelated document tabs. Rename status now distinguishes rename from move. Existing file confirmation, drag/drop and context menus retained. No HDL refactor or FPGA changes.
- Added core regression exercising actual nested file rename, folder rename, delete, visible row depth and expansion, unchanged snapshot equality and preserved HDL contents. Native build, selection/scroll/focus, keyboard behavior and immediate explorer updates still require CI and owner acceptance. Existing depth limit and lazy-loading requirements remain open.

## Session 019 — FS-02 transfer safety foundation

- Owner confirms immediate rename synchronization. CI 49141790132 at 4c08321 succeeded. Added shared WorkspaceTransfer core: deduplicate parent/child selections, reject top-level symbolic links, keep-both copy naming, no-replace moves, guarded case-only rename with rollback/recovery path. Integrated existing duplicate/import/move paths. Tests cover nested selection, collision, original content, case-only rename and symlink rejection. New build/test execution pending; no phase gate advanced. Copy uses saved disk bytes; large synchronous copies, nested symlink and external race audit remain open.

## Session 020 — FS-02/03 native clipboard and batch operations

- Implemented Set<URL> deferred sidebar selection with stable primary, single-item open behavior, collapse/refresh pruning and selection remap. File URL copy/paste interoperates with Finder; explicit in-app Cut moves only when clipboard revision and original file identities match. Partial successes leave failed cut entries for retry; clipboard modified by another app is not overwritten. Copy uses saved disk contents, not unsaved buffers. Sidebar-focused Cmd+C/X/V/D handlers and context/menu alternatives added; editor/terminal clipboard routing untouched. Batch duplicate and Trash/permanent delete use parent/child deduplication; one confirmation lists targets, revalidates identities and dirty buffer contents, and closes only successfully deleted tabs.
- No native tests run in this checkpoint. GitHub CI and owner keyboard/clipboard/rename/delete tests required; large-copy responsiveness, external race/symlink hardening, external Finder moves, multi-item drag, lazy/hidden tree and document acceptance remain open. No FPGA changes or acceptance gate closure.

## Session 021 — FS-06 lazy explorer and hidden-file preference

- Added loadVisible to immutable WorkspaceFileNode: only root and expanded directories are enumerated, hidden files optional, child symlinks treated as leaves, generated build folders still excluded. Preserves remembered descendant expansion, reveals ancestors for IDE-created/renamed/moved items, prunes invisible selections, refreshes on expand/collapse, and retains open-document parent directory watchers. Hidden visibility preference persisted in UserDefaults and accessible through project/File Operations menus. Added core test for 12-level navigation, collapsed children, hidden visibility, ignored build folder and symlink cycle.
- Executed standalone Linux Swift 6.2.1 XCTest probe from copied WorkspaceTransfer source and containment helper: one test, zero failures, covering keep-both copies, move collision, nested deduplication, recursive-copy rejection, case change on case-sensitive filesystem and top-level symlink rejection. Not a full native macOS test or proof of APFS case-insensitive rollback branch. GitHub runs 49143616473 and 49143762477 were in progress/queued at last fetch. This new checkpoint's CI and owner UI acceptance pending. No P01 gate closure; document recovery, multi-drag, asynchronous large transfers and broader filesystem races remain open.

## Session 022 — UI-107 / FS-107 fixed toolbar and explorer keyboard routing

- Owner reports previous filesystem operations work except most keyboard shortcuts; screenshots show native split toolbar shifts horizontally as explorer hides. Replaced NavigationSplitView with independent content-only sidebar width layout; stable window toolbar contains explicit toggle. Native sidebar hosting subtree stays mounted, clips content to animated width, and remembers visibility/drag width. Existing editor/bottom panel untouched except editor focus intent. Minimum/maximum widths and accessibility adjustment included.
- Source shows editor first-responder assignment on every new/activated document, competing with sidebar-focused key handlers and menu shortcuts. Explorer single selection now previews without requesting editor focus; explicit tab click/normal open/diagnostic navigation requests editor focus. A local key monitor consumes recognized explorer shortcuts only for the actual first responder in the dedicated sidebar host, matching key window, visible state and no modal/palette. No global Cmd+C/X/V override, no interception of terminal/editor text responders. Deferred existing filesystem action guards preserved. Cmd+A selects visible items, both delete key codes handled, repeats consumed, context menus retained. Added pure shortcut decoding core regression. Actual AppKit focus dispatch/animation not testable here; CI and owner retest pending. No FPGA changes, no acceptance gate closure.

## Session 023 — DOC-06 unsaved document recovery

- Owner confirms previous sidebar animation and shortcut checkpoint works. Reviewed plan/checklist and prioritized P01 document safety before accepting P02. Added binary property-list recovery snapshots per document UUID in user Application Support/VerilogIDE/DocumentRecovery, private directory and file permissions, bounded records, atomic updates, no source writes. 0.5s coalesced capture after synchronous text updates; flush on application resign, refresh dirty snapshot after path remap. Successful save/reload and explicit close/discard remove only that document's record. Quit removes open-document records after confirmed close. Recovery menu presents explicit restore, preserves original baseline/encoding, flags missing or changed source, skips already-open paths and retains failed records. Warning icon exposes recovery write failures. Added core tests for round-trip/Unicode/CRLF, replacement, missing source, conflict save rejection, cleanup and corrupt/link records. Native build and forced-stop/relaunch tests pending; no guarantee for last debounced edit or recovery after disk failure; large snapshots write synchronously after debounce. No FPGA or editor-rendering changes. Phase gates remain open.

- Pre-publication review: changed trailing debounce to a bounded 0.5-second coalescing timer so continuous typing still checkpoints; prevent resign-active flush from recreating discarded snapshots during successful termination, reflush if termination canceled, propagate directory permission failures instead of treating all errors as missing. Removed duplicate recovery menu entry. Previous checkpoint CI run 49146134176 independently confirmed successful. No native recovery acceptance yet.

- Focused verification before publication: copied DocumentRecovery.swift into a Linux Swift 6.2.1 probe and verified git hash-object matches final Git blob a861f2fcbf84b35143c6ec3c0c74312e4859dc82. Compiled with swiftc -swift-version 6 -strict-concurrency=complete -warnings-as-errors and ran 14 assertions, all passed: absent directory, Unicode/CRLF/baseline round trip, untouched original, listing, 0600 permissions, missing source, updated path/snapshot, corrupt rejection/retention, linked read/write/remove rejection, preserved symlink target and idempotent cleanup. This probe covers the store only; the committed XCTest conflict-save assertion and AppKit lifecycle require macOS CI/owner testing. No full native test claim.

## Session 024 — FS-108 Swift 6 event monitor result

- Owner reports NSEvent Sendable warning in WorkspaceViews.swift. At 5545deb the monitor closure returns NSEvent? directly from MainActor.assumeIsolated; the result must conform to Sendable. Apple AppKit event monitor documentation guarantees main-thread callbacks. Kept synchronous bridge and returned only Bool (route(event) == nil); outer callback returns original event unchanged or nil, including released-host pass-through. No changes to focus, key decoding, filesystem actions, toolbar or recovery.
- Executed a standalone Linux Swift 6.2.1 probe using an explicitly unavailable Sendable conformance on a mock Event class, matching the closure/weak-host shape: swiftc -parse-as-library -swift-version 6 -strict-concurrency=complete -warnings-as-errors; compilation and three runtime assertions passed (original event identity, consumed nil, released host pass-through). This is not a native AppKit compilation. Prior recovery checkpoint CI run 49147304718 fetched as completed/success. New native CI and owner warning/shortcut verification pending.

## Session 025 — 2026-12-14 / ED-106 cursor status publication

- Owner screenshots of missing and_gate design simulation show expected Icarus Unknown module type diagnostic at and_gate_tb.v:12 and a separate SwiftUI runtime breakpoint. Stack identifies EditorTab.cursorLine.setter, EditorPane onCursor, Coordinator.publishCursor, selection callback and CodeEditor.updateNSView. This confirms the editor boundary suspected earlier, independent of FS-104/105. Reviewed all cursor publication call sites: programmatic selection for diagnostic navigation/reload can synchronously call the delegate within updateNSView.
- Changed only cursor-status delivery to one pending main-queue publication per coordinator, reading current selection/line map rather than a stale position. Weak references and active/current-document/attached-window guards prevent delivery to detached editors. Explicitly request a refresh after reload and diagnostic jump even if AppKit omits selection notification. Existing onCursor equality guards, selection/scroll behavior, gutter and synchronous text binding retained. No simulation or FPGA changes.
- Standalone Linux Swift 6 strict-concurrency mock of scheduling logic compiled with warnings-as-errors and passed six assertions: no immediate callback, latest position coalescing, inactive suppression, detached document suppression, detached window suppression and subsequent delivery. This is not an AppKit integration test. Native CI and owner runtime breakpoint retest pending: simulate missing module, click diagnostic, check cursor and line selection, switch tabs quickly, type and immediately Save/Run, repeat valid simulation.

## Session 026 — 2026-12-14 / ED-06 bracket editing checkpoint

- Owner confirms missing-module diagnostic now works. CI run 49233947317 at 0c41209 completed successfully. Record specific acceptance without closing broader editor gates.
- Added bounded UTF-16 HDLBracketIndex to the core. Matches nested (), [] and {} outside comments, strings and escaped identifiers; mismatched nesting is not matched across the failure. Native editor caches index per text revision; selection updates underline matched delimiters independently of find backgrounds. Explicit single-character keyboard input inserts pairs, wraps selection or skips an already matched closing delimiter, using native insertText; no interception of paste, command/option shortcuts, marked IME text or plain-text files. Existing text synchronization, native undo manager and gutter preserved. Core XCTest cases cover lexical exclusion, Unicode/CRLF, nested matching, malformed input, selection wrapping, closer skip and size bound. Native undo/selection and visual verification pending. No FPGA changes. P01/P02 gates remain open; module-aware completion and indentation improvements next.

- Pre-publication review: ensure language changes invalidate bracket state, avoid clearing underline attributes when no match was or is drawn, and avoid moving the caret if native pair insertion is rejected. Standalone Linux Swift 6.2.1 compiled the exact core source (git blob f8c2bf3faf65389b047851bb28c10dfe5509e9e4) with -swift-version 6 -strict-concurrency=complete -warnings-as-errors; 18 assertions passed. Initial probe harness needed @MainActor annotation for its test counter; product core did not require changes. This is a core-only probe, not native AppKit verification. Test typing each delimiter, wrapping, closer skip, undo/redo, comments/strings, plain text, find highlighting and immediate Save/Run on Mac.

## Session 027 — 2026-12-14 / ED-15 and ED-16 intelligent editing

- Owner confirms bracket editing works; previous CI run 49235329749 at bb8d627 fetched as success. Separate TPC diagnostic pause cleared on Continue without captured stack, so no speculative fix. Existing comment/duplicate/move/Tab commands were already present; replaced their text transforms with a shared UTF-16 line-edit core that preserves CRLF/lone CR and moves final unterminated lines correctly. Shift-Tab now outdents even without a selection. Native edits still use NSTextView.insertText, and selection only moves after confirming insertion. Smart Return uses lexical block/delimiter anchors, dedents leading closers, splits existing delimiter pairs and adds supported closing block tokens only at EOF; Space dedents a completed closing keyword. Plain text preserves indentation without HDL completions. Existing bracket engine and synchronous text binding retained.
- Ctrl+Space uses native completion UI with active-buffer lexical identifiers, project module names and keywords/tasks; F12 or Cmd+Option+G navigates to a unique module definition, reporting known ambiguity/missing results. Scans up to 512 directory entries, 128 documents and 2 MiB; ignores generated directories, uses current open buffers over saved files. Explicit synchronous lookup only, not background indexing or full semantic scope/port resolution. Core tests added for newline/closers, comments, CRLF, Unicode, line moves, project declarations and unsaved overlays. Native macOS UI testing and large-workspace profiling pending. No FPGA work or acceptance gate closure.

- Review added continuation indentation for unbraced control statements/case labels and guarded missing closer insertion immediately before a distinct enclosing closer (e.g. begin before endmodule), in addition to EOF. Existing matching closers and ambiguous nested end/end are not duplicated. Faster ASCII identifier classification and local line-prefix check for Space. Added regression fixtures. Native UI validation remains pending.

- Added lexical port extraction for ANSI/simple non-ANSI module headers (including parameter lists, dimensions and default expressions), and contextual named-port completion for simple/parameterized instance connections when exactly one known module declaration matches. Other contexts use active-file identifiers/module names/keywords. Tests added; macro-expanded/interface/complex syntax and native popup behavior remain outside verified coverage.

- Verification: copied final HDLEditing.swift, EditorLineMap.swift and DocumentSafety.swift to isolated /tmp/hdl-edit-probe and verified their Git blob hashes exactly match the proposed commit (b4b90ee688f618dd85233b3a17f557597110e71e, d685b12eda9bfb9a720d1721d9aacf7eed2ec3eb, 95675fdeeec689fc6b10b187bd498653bac989ed). Swift 6.2.1 x86_64 Linux: swiftc -swift-version 6 -strict-concurrency=complete -warnings-as-errors HDLEditing.swift EditorLineMap.swift DocumentSafety.swift main.swift -o probe && ./probe. 36 assertions; 0 failures (31 original editing/navigation assertions plus 5 port recognition assertions). Native AppKit/Xcode compilation, actual undo/redo, popup key delivery, focus, and responsiveness need CI and owner test. User tests: begin/endmodule completion in scratch file, existing closer no duplicate, case/if indent, Space/Return dedent, Cmd+/ toggle, Tab/Shift-Tab, Cmd+Shift+D, Option+Up/Down including final line, Ctrl+Space local signal/module and .port prefix, F12/Cmd+Option+G from instance type, unsaved rename/ambiguous definitions, immediate Save/Run. Scope stays P02; do not mark the whole phase accepted.

## Session 028 — ED-07/08 search and navigation

- Previous CI run 49238176466 independently fetched successful. Owner requested continuation; no detailed prior UI acceptance assumed. Introduced EditorSearch core with literal case-sensitive/insensitive search, whole-identifier boundaries, UTF-16 ranges, wrapping navigation and capped 10,000 matches; Replace All refuses truncated matches or oversized output. Native engine uses current document snapshot, avoids selecting first match on ordinary text changes, updates ranges immediately after replacement and rejects stale/inactive/closed commands. Removed delayed line-flash callbacks; match backgrounds remain independent from bracket underlines. Find bar gains case/word controls and match status, horizontal scrolling for narrow windows. Added Go to Line via Go menu/palette, validated against current document line map. Project search generation invalidated on query changes and project refresh; asynchronous results cannot overwrite a newer request. No changes to simulation, terminal or FPGA.
- Exact EditorSearch.swift blob acaa88ab902fb67789918611a7a2001163b3702b compiled locally on Linux using swiftc -swift-version 6 -strict-concurrency=complete -warnings-as-errors; 10 assertions passed covering case, identifier boundaries, UTF-16, wrapping, match cap and replacements. Core tests committed. AppKit build/undo and real UI pending. Project search still uses saved disk content and existing bounded hit count; whole-word matching is conservative for non-ASCII. Native tests: search multiple matches, case/word toggles, edit during find, replace with text containing query, Replace All then undo, tab switching, close/reopen, Go to Line final empty line, rapid project searches. No gate closure.

## Session 029 — ED-108 native Find/Replace compiler regression

- Owner reports actor-isolated initializer compile error. Independently retrieved failed native CI 49280821703 job 151622884195 logs: 32 core tests passed, sample verification passed=6 failed=0, Xcode compilation failed at CodeEditor.swift:435:26 on `let findEngine = EditorFindReplaceEngine()`. ED-17 introduced a main-actor engine into a coordinator constructed synchronously. Added `nonisolated init() {}` to the engine, whose initial fields are only Sendable EditorSearch/String?/Bool/Int values. Preserve main-actor isolation for search mutations and AppKit access. No behavior changes or warning suppression.
- Linux Swift 6.2.1 mock with the same initial property types, nonisolated coordinator construction, explicit initializer and main-actor mutation compiled and ran in Swift 5 and Swift 6 language modes with `-strict-concurrency=complete -warnings-as-errors`. The original synthesized initializer also compiled on this Linux toolchain, so the exact older/native SDK diagnostic is not reproduced locally; native Xcode build remains the authoritative verification. New CI and owner rebuild pending. Prior gate remains open.

## Session 030 — ED-108 / ED-19 complete caller compatibility

- Owner reports four further compile errors from the initializer-only patch: discardCommands at lines 444/464, update at 466, render at 810. Reviewed current CodeEditor coordinator and all engine entry points, retaining its existing delegate isolation semantics. The explicit @MainActor on the engine is incompatible with the owner SDK's synchronous nonisolated coordinator. Rather than propagate actor isolation through unrelated delegate and NSEvent interfaces, use a private-per-coordinator, main-queue-confined engine with dispatchPrecondition(condition: .onQueue(.main)) at discardCommands, update and render. The default initializer contains only value state. All existing call sites already originate on the main queue (NSViewRepresentable view updates and explicitly main-queued work); all mutations remain synchronous at their current execution points. No changes to matching/replacement/undo behavior. This is runtime-enforced queue confinement, not compiler-enforced actor isolation. No unsafe Sendable conformance, annotation suppression, or asynchronous workaround.
- Local Linux Swift 6.2.1 strict-concurrency mock: initial alternative using MainActor.assumeIsolated with the non-Sendable coordinator failed strict checking (sending self risks causing data races), so rejected. Final queue-confinement mock compiled and executed in Swift 5 and 6 language modes with -strict-concurrency=complete -warnings-as-errors; all four call shapes passed in each. Negative test called discardCommands from a global queue, rejected by dispatchPrecondition (exit 132). Mock only, not native AppKit compilation. CI run 49566470020 was queued at audit time; replacement native CI and owner rebuild pending. Do not close ED-17/18/19 gates yet.

## Session 031 — ED-20 / UI-09 immediate dedent and compact gutter gap

- Owner screenshots show `endmodule` indented by four spaces while `module` starts at column one, and excessive blank area between ruler and column one. Existing closingSpace/newline require a subsequent boundary key. Added typedCloser plan for a complete leading closing keyword on the final direct character; reuse existing lexical opener matching and preserve the original suffix, UTF-16 offsets and caret. Native event monitor intercepts only HDL direct single-character input with no Cmd/Option/Control/marked text, then applies one native edit using existing synchronous apply path. Paste, undo and ordinary incomplete keywords pass through. Added positive/negative XCTest cases (owner example, nested end, case, CRLF, suffix comment, existing identifier suffix, comment/string/escaped identifiers, selections, unmatched/already-aligned). No simulation changes.
- Reduced production horizontal textContainerInset from 12 to 2 pt and lineFragmentPadding to 2 pt, and line-number trailing margin from 8 to 5 pt. Vertical inset and 48 pt independent sibling gutter width remain unchanged. New gap is a design target, not measured native screenshot. Native CI and owner keyboard/undo/visual regression pending. Prior ED-19 run 49567300472 queued when checked. No acceptance gate closure.

- Local verification: direct raw GitHub download unavailable (DNS), so reproduced the affected typedCloser/closingSpace/newline methods, their lexical/line helpers and EditorLineMap in an isolated Swift probe, excluding unrelated line commands and symbol indexing. Compiled with swiftc -swift-version 6 -strict-concurrency=complete -warnings-as-errors and ran 31 assertions, zero failures. Tested owner example, nested begin/case/function/task/generate/fork, CRLF and Unicode, caret offsets, suffix comments, incomplete tokens, comments/strings/escaped identifiers, unmatched/aligned closers, existing identifier suffix, selected text and multi-character input. Extracted-method test, not a full repository or AppKit build. Committed integration XCTest covers owner example and core negatives. Native visual and undo checks remain open.

## Session 032 — ED-09 / ED-21 editor performance checkpoint

- Owner confirms immediate closing-keyword alignment and compact gutter spacing work. ED-19 native CI 49567300472 completed successfully; 6746184 CI 49569239561 was queued at audit. Shared production gutter receives the coordinator's immutable line map at initialization, text changes and reloads; standalone lab hosts retain their own notification-based map. Stream UTF-16 units instead of allocating a duplicate full buffer; CRLF and final empty lines preserved. Removed unconditional gutter redraw from unrelated SwiftUI updates; explicitly redraw for font changes. Guard deferred highlight against detached document. Search engine tracks paint dirtiness and selected match; unchanged updates do not repaint and selection-only changes recolor at most two matches; document/query changes still clear/rebuild. Explicit 262144 UTF-16 syntax coloring budget, consistent with advanced lexical engine limit; visible large-document notice, no truncation or change to native text, find or save behavior. This is a bounded fallback, not incremental syntax highlighting. Added streaming line-map equivalence and budget XCTest. No terminal or simulation changes; P02 gate remains open pending native testing.

- Local exact-blob verification: copied EditorLineMap.swift to /tmp/verilog-ed21, git hash-object returned 57a1b9a4e2b544d36b1cd20438107a54e19e913d, verified against candidate commit. `swiftc -swift-version 6 -strict-concurrency=complete -warnings-as-errors EditorLineMap.swift main.swift -o probe && ./probe`: 2403 documents and 12018 assertions passed, comparing streaming starts with original array-based reference, length, start/mid/end round trips, and size-bound edges. Includes 40,000-line HDL and 500,000 repetitions of mixed Unicode/CRLF. Native rendering optimization additionally avoids full foreground reset on subsequent plain/large-document edits after prior syntax paint is cleared; wrap preference explicitly invalidates gutter. No native timing benchmark performed. Owner tests: edit small/large HDL, cross size threshold, switch plain/HDL via rename, wrap/font/scroll, search and Replace All/undo, immediate Save/Run. Full P02 gate remains open. Next implementation checkpoint P03 terminal, subject to outstanding regression fixes.

## Session 033 — CLEAN-06 / P05 targeted cleanup fix

- Owner supplies 8085 tree and authorizes correcting Clean before P03. Previous command only removed build/sim wholesale and .vcd/.gtkw by extension; confirmed WaveformManager writes `.ide.gtkwaverc` with exact zoom content. New SimulationCleanup core scans configured output and timestamp-shaped build/sim run folders, bounds 4096 entries/512 candidates, recognizes VVP shebang/version, Icarus VCD, IDE-marked save/wrapper/Tcl and exact IDE rc content, skips unrecognized and protected paths, symlinks, open files and other devices. Explicit scrollable native preview lists every candidate with reason; cancel default, no mutation before confirmation. POSIX openat/O_NOFOLLOW, fstatat and unlinkat verify file identity and remove files individually; directories only if planned empty and rmdir succeeds. Recheck active root/settings, busy state and open tabs after modal. Preserve history/logs/diagnostics; clear selected waveform only when its path was removed; log failures and refresh tree. Unknown register_bank_gtkwave.tcl cannot be classified from filename alone; preserve unless marked. Disable existing unsafe recursive auto-prune until manifest-based retention. No changes to source/testbench, terminal or FPGA. Legacy signatures are heuristic, explicit confirmation required; external runner concurrency and final compare/unlink race remain limitations.
- Exact local SimulationCleanup.swift blob 2af78e0d2c236e4a7aa27130ba8d313fa2202f4d compiled with Linux Swift 6.2.1 `-swift-version 6 -strict-concurrency=complete -warnings-as-errors`; 32 assertions passed in isolated temporary 8085-style fixtures, including content detection, source/unknown/custom preservation, open-file exclusion, changed file/nonempty directory rejection, output directory protection and symlink replacement. Added repository XCTest. Actual Mac compilation/alert/GTKWave integration pending. Previous ED-21 native CI 49572892396 completed successfully. Full CLEAN gates remain open; no user files were touched in this session.

## Session 034 — 2026-12-15 / P05 CLEAN-06 native regression

- Fetched main and verified local, remote HEAD and origin/main at fb573410ed53662fc8d10c29ef144ac3097fa8ea. [CI 49585987873](https://github.com/padamatageethasrinivasu137/VerilogIDE/actions/runs/49585987873) failed three assertions in one cleanup test. Reproduced all three on arm64 macOS 27.2.1, Xcode 27.2, Swift 6.4.2, Icarus/vvp 13.0. The first sandboxed attempt could not write the compiler cache. Native rerun executed 35 tests.
- SimulationCleanup.swift now prunes only real directories. That change alone made the original focused test pass. Tightened VVP and waveform header checks and excluded multiply linked files. CoreTests.swift adds a temporary 8085-style project, real compilation and simulation, mixed unknown files, hard links, post-preview document protection, nested removal, repeat preview and byte checks. Updated the plan, ledger, register, README and integration notes. No personal project accessed.
- Final swift test --package-path Packages/VerilogIDECore passed 36/36 with both cleanup tests. Scripts/verify_samples.sh on the working tree passed 5/6 (BASE-106). Running the same script from a temporary git archive of HEAD Samples and Scripts/verify_samples.sh passed 6/6. Ran the separate test_all.sh Debug xcodebuild step with arm64 destination and signing disabled. Build succeeded with no Swift warnings. Xcode reported skipped metadata extraction because the app has no AppIntents dependency. Verified the original sample/history, scheme diff and untracked Package.resolved checksums unchanged.
- UI verification pending. On a disposable project run a simulation, invoke Clean while busy, then after completion inspect all paths, cancel and verify unchanged files. Reopen Clean, confirm only disposable output, check explorer and waveform reset, then repeat for an empty preview. Manifest ownership, automatic retention and external run protection remain open. Next work is TERM-01–09. This session's commit is identified by this report entry.

## Session 035 — 2026-12-15 / P03 TERM-01 through TERM-09

- Published session 034 as 29a2f4bc8678215dd5ec518fcfce797c36719ba2. Verified local main, origin/main and live GitHub HEAD. CI runner unavailable (BASE-107). Same Mac and toolchain. Checked SwiftTerm checkout 5c83a9d214e7354697624c11deb4e488bdcfabad against the project pin and compared its MIT license with the Debug resource byte for byte.
- TerminalView.swift uses the account login shell, avoids a second blocking shell for PATH detection, bounds queued reads to 64 KiB, sends paste delimiters and content together, exports Unicode via the selection decoder, reports exit codes, retains the selected pane per tab and supports resizable native splits. One direction per tab, four panes maximum. Added scoped native Find over a stable snapshot, context actions, font settings in Sheets.swift and status/error observation. VerilogIDEApp.swift observes terminal commands and delays quit for child reaping. AppState.swift preserves terminal focus for ordinary file opens. Navigation to a specific line remains explicit. Updated the plan, ledger, register, README and integration notes.
- Added Scripts/verify_terminal.sh and Scripts/TerminalRegression.swift. The probe uses production sources and Xcode package objects with a separate AppKit entry point, temporary home and working directories. Early checks exposed incorrect zsh test syntax, a race sending input before the shell prompt, a Python fixture closing stdin, missing AppKit event pumping and a nonstandardized temporary URL. Corrected the probes. A real wide/combining export failure led to TERM-106.
- Final local verification passed 36 core tests, 6 committed sample checks via temporary archive (BASE-106 still applies), Debug and Release Xcode builds with signing disabled. No Swift or concurrency warnings. Both builds reported only skipped AppIntents metadata extraction. Native probe passed 57 checks including login zsh, Git pipeline, Python REPL, Ctrl-C/D, Vim alternate screen and resize, nano (system Pico), top, SIGWINCH geometry, Unicode, ANSI colors, scroll region, 128 KiB ordered input, bracketed paste framing, 15,000 lines, history bounds, errors, selection, font, split orientation, four concurrent shells across two tabs, cwd, source open, key-window responder, Find bar, context menu construction, close and shutdown. The probe did not overwrite the system clipboard.
- Manual acceptance remains open. In the built app, open two tabs, use both split buttons, drag dividers with Vim running, select and copy text with the mouse, paste into the other pane, search for output, switch to a source and verify editor shortcuts and sheets. Try quitting with a dirty scratch file and a running job, first cancel then confirm. Check actual process exit. Settings → Terminal should persist across launch. Review accessibility and light/dark rendering. Next safety work is SIM-105, SIM-04/05/07 and WAVE-03. No owner or release gate advanced.

## Session 036 — 2026-12-15 / P04 SIM-02–08, WAVE-01–04, CLEAN-06

- Baseline 3e1ba5a82731710bea8ada556b99f4b8b0c1727a on main. Verified session 035 published with matching local, origin/main and live GitHub HEAD. Same Mac and tools as session 034. Four owner changes remain excluded.
- SimulationManager.swift, SimulationOutput.swift and ProcessRunner.swift isolate compilation and runtime, reject unsafe literal paths, snapshot cancellation before launch, protect previous results, and limit capture to 4 MiB per stream and 5,000 runtime lines. The previous removeItem could recursively delete a directory named by the testbench. Staging keeps the parent-relative layout. Validation precedes publication, which uses exclusive rename for new paths and checks device, inode, size, link count and change time before replacing a previously published file. Receipts are currently per manager. Unknown collisions get a separate file. No unverified directory pruning.
- SimulationPreferences.swift, Sheets.swift, AppState.swift, AppState+Run.swift and WorkspaceViews.swift add canonical project settings, overrides for language, top, ordered inputs, defines, includes, quoted flags, timeout and output directory, and a Previous label. Waveform.swift accepts time zero and keeps generated GTKWave settings private. Updated plan, ledger, register, README and integration notes.
- SimulationRunTests.swift adds eight temporary regressions covering real Icarus compilation and diagnostics, wrapper, time zero, nested dump, source byte checks, spaced paths, header and defines, settings reset, unknown file/directory collisions, changed output, linked build tree, reused run ID, cancellation, timeout, rerun and stream bounds. Scripts/verify_terminal.sh now builds WorkspaceRegression.swift alongside TerminalRegression.swift. A probe build raced the source-list edit and initially missed the new file. A timer capture warning was fixed with main actor isolation.
- The GTKWave probe now starts a verified child with a disposable waveform and sentinel settings files, reruns Icarus to replace the VCD at the same URL, hides that viewer, establishes a key IDE window, then checks the reused viewer's PID against the foreground application. Initial focus checks were intermittent (WAVE-104). Added cooperative activation from the current app and a single retry when the IDE still has focus. 76 checks passed including viewer exit, save conflict, unchanged waveform/history, busy Clean, native scrollable preview, Cancel, confirm and repeat. The IDE received no Tcl reload acknowledgement. Use Reload Waveform in GTKWave.
- Verify manually on disposable projects with more than one testbench. Set and reset an explicit top and ordered files, inspect history while switching roots, stop during indexing and compilation, change the waveform duration and check the actual viewer contents and zoom before and after manual reload. Close and reopen the viewer. Check keyboard routing and dirty quit from session 035. Keep automatic retention off pending durable ownership. HDL still runs with user privileges. The fresh runtime directory affects data paths relative to the previous simulation folder. No owner acceptance or release tag.
- Final arm64 Mac gate passed 44/44 core tests, 6/6 samples from a temporary committed archive (BASE-106 remains), unsigned Debug and Release builds and 76/76 native checks with VERIFY_GTKWAVE=1. Both builds emitted only skipped AppIntents metadata extraction. No Swift warnings. Confirmed foreground PID on two consecutive complete probe runs after adding the retry. GitHub could not acquire the P03 runner (BASE-107).

## Session 037 — 2026-12-15 / P05 CLEAN-01–06

- Verified published main baseline 079dc4066b3979bc68bf8db2e901324d7b2f99a8 against origin/main and remote HEAD. GitHub connector and gh listed no P04 run at initial checks. No CI pass assumed. Same Mac and tools as session 034.
- Added ArtifactManifest.swift. SimulationManager.swift records individual compiler, generated wrapper and published waveform identities under a project directory lock. SimulationCleanup.swift rechecks change time, node identity, hard links, open-file aliases and lock availability. Untrusted files in the checkout cannot supply the manifest. Normal Clean uses the private catalog. Explicit legacy review keeps the earlier content-based workflow available. The bounded catalog drops authority over expired entries.
- SimulationPreferences.swift and Sheets.swift add an opt-in per project. AppState+Run.swift uses a fresh list of open documents for retention after success. AppState.swift and VerilogIDEApp.swift distinguish verified and legacy review. Default retention is off. Ten recent recorded builds are protected. Older verified executables, wrappers and resulting empty run folders alone are eligible for automatic removal. Updated the five development records and integration notes.
- SimulationRunTests.swift adds four adversarial tests. Scripts/WorkspaceRegression.swift adds eleven app runs after setup and checks default policy, ten retained builds, history and a copied user waveform through native Clean. On temporary projects the focused suite passed 12/12. Final gate passed 48/48 core tests, 6/6 committed temporary samples, unsigned Debug and Release, and 89/89 native checks with GTKWave. Only skipped AppIntents metadata extraction in Xcode. BASE-106 still applies to the owner working tree.
- Restrictions and next checks. Manifests contain up to 128 recorded runs per root. Private GTKWave controls and arbitrary extra or partial testbench output are excluded. Filesystem locks require cooperation. With a disposable project, restart the app and review Clean again. Compare legacy review against an extensionless Icarus executable and a personal copy, then cancel. Test Settings and open documents across two app instances. P06 workspace integration follows. No owner gate closed or release tagged.

## Session 038 — 2026-12-22 / ED-22, BASE-107 and P07 preparation

- Inspected main at d48223c and compared the source blobs used for this work against GitHub. No access to the owner's Mac checkout. Preserved the rest of the remote tree, including sample data.
- [8ac64ea](https://github.com/padamatageethasrinivasu137/VerilogIDE/commit/8ac64eaffa2c532ef9451c8d1d9ce05f8c1d70f6) configures the AppKit source view to retain straight quotes and disable automatic dash, spelling, replacement and spacing edits. No document migration, key remapping or system-wide preference changes. The new editor probe mounts CodeEditor, checks both quote keys and the document binding, and checks intentional Unicode on load and insertion.
- [ee36f0d](https://github.com/padamatageethasrinivasu137/VerilogIDE/commit/ee36f0dde21c4d91e5350c13c03266e2356eca2f) uses an Intel Mac runner with a manual Apple Silicon option. The sample capture uses a disposable project containing two bundled source files and renders only the workspace view. The previous Apple Silicon job was queued when superseded. All six Linux samples passed on both revisions, including [job 157873214952](https://github.com/padamatageethasrinivasu137/VerilogIDE/actions/runs/51122967904/job/157873214952).
- On Debian 13, bash -n passed for all shell scripts. Parsed both issue forms and the workflow, verified local documentation links and checked git diff --check. Scripts/test_all.sh correctly refused a non-Mac host. Scripts/verify_samples.sh required Icarus, which was available on CI only.
- Added quick start, HDL example, student mux exercise, contribution and security guidance, issue forms, PR template, release preparation and development notes. Owner requested that licensing remain pending. No stable tag, distribution binary, or invitation sent. Manual tab switching, save/reopen, undo and physical keyboard acceptance remain open.
- [Intel macOS verification 51122967904](https://github.com/padamatageethasrinivasu137/VerilogIDE/actions/runs/51122967904) succeeded at ee36f0d on macOS 26.7.3, Xcode 26.6, Swift 6.3.3 and Icarus 13.0. Scripts/test_all.sh passed 48 core tests, six Icarus fixtures, unsigned Debug and six native editor checks including both quotes and synchronization with the document. Scripts/build_app.sh built unsigned Release. Xcode reported skipped AppIntents metadata extraction. Actions warned that checkout and artifact upload v4 target deprecated Node 20 and ran on Node 24. The full interactive terminal/GTKWave suite was outside this run.
- Reviewed the native 1140 × 712 workspace view from artifact 17575588515. It shows the mux2_demo explorer, tabs, highlighted testbench and status bar. Only the view content was captured, without window chrome. Added the original PNG to the README. Compared its Git blob hash to the uploaded bytes. Documentation checks passed for 23 relative links and anchors. Subsequent commits change documentation and templates only. No Apple Silicon acceptance inferred.

## Session 039

2026-12-25 · P06 UI-01 · Parent 86ca4bd · Commit containing this entry

- Earlier SCOPE-01/02 implementation still needs native review. The first independent P06 change addresses the compact toolbar. WorkspaceViews.swift retains Explorer, panel and settings access around Run, Stop, Waveform and Clean. New File, New Folder, Open Folder, Save and Save All remain in File with existing shortcuts.
- VerilogIDEApp.swift mirrors toolbar availability in Build. AppState.swift shares the Clean condition between the toolbar and both cleanup commands. Action-level checks and cleanup behavior remain unchanged.
- TerminalRegression.swift exercises all eight combinations of project presence, busy state and viewer launch in the existing native probe, including the editor-only CI path. The probe restores the initial state and performs no cleanup.
- Linux checks verified the eight input blob hashes against main. A source assertion failed on the original toolbar and passed after the change for action order, File fallbacks, navigation and menu/toolbar conditions. git diff --check passed. Swift, Xcode and Icarus were unavailable locally. Native probe and build results require the associated Actions run.
- At 960×600 and 1280×820 check title, traffic lights, sidebar toggle and action visibility. Try Stop while idle and running, open a waveform twice, verify Clean during launch and after completion, then check File shortcuts. The content-only CI screenshot excludes the title bar. All acceptance gates remain open. Licensing and release approval remain pending.

- [GitHub Actions 51784372402](https://github.com/padamatageethasrinivasu137/VerilogIDE/actions/runs/51784372402) passed at [cfc5a13](https://github.com/padamatageethasrinivasu137/VerilogIDE/commit/cfc5a130787b6eb9c1b762751973324773ba6f03). Intel macOS passed 48 core tests, six Icarus samples, eight Clean availability checks, six editor checks and unsigned Debug and Release builds. Linux passed all six samples independently. Xcode skipped unused AppIntents metadata extraction. Actions reported Node 20 deprecation for checkout and upload-artifact v4. Actual toolbar visuals and physical shortcut checks remain open.

## Session 040

2026-12-25 · P06 UI-02 · Parent fff756a

- Owner reported that UI-01 works generally. Detailed chrome, size and physical keyboard checks remain open.
- ContentView and WorkspacePanelLayout share automatic sizing and bounded adjustments. The original preference key retains positive widths. A two-point drag threshold separates taps from resize gestures. The seven-point divider counts toward the available width. WorkspaceViews adds an Explorer heading and truncates long project names with a path tooltip. Native selection, file operations, toolbar and bottom panel logic remain unchanged.
- CoreTests covers reference and minimum window widths, saved preferences, invalid values, constraints and drag deltas. Native verification uses GitHub Actions. On a Mac, double-click the divider for automatic sizing, compare 1280×820 and 960×600, drag to a custom width, hide and restore, then relaunch. Check expansion, selection, editor and terminal state. Licensing and release approval remain pending.

## Session 041 — 2026-12-25 / REL-05 licensing decision

- Owner authorized the standard MIT license for original code, Copyright (c) 2026 Padamata Geetha Srinivasu, and confirmed intent to keep official VerilogIDE free and open source. Audited main at 1429e24; details and upstream links in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). No identified dependency blocker for this source license. Existing third-party notice and dependency revision preserved.
- Added root LICENSE, updated README, contribution and release documents, and recorded the decision in plan/checklist/problems. Added root LICENSE to application resources and a build-script comparison for both license files. No application logic, dependencies, samples or acceptance criteria changed.
- Static checks: all 94 fetched text byte lengths match the tree, SwiftTerm notice equality passed, relative Markdown link targets resolved, license header/resource references checked, and bash -n on Scripts/build_app.sh passed. Current tree and upstream manifest/notice reviewed; repository commit authors associated with the owner account. Source-level checks only, not a comprehensive external code-origin or historical asset audit. Native build and candidate bundle verification required; REL-05/06 and all prior acceptance gates remain open. No release or v1.0.0 tag created. Next development task unchanged: P06 native acceptance.

## Session 042 — 2026-12-25 / DOCS-01–05

- Audited public main at 0904308 (MIT license checkpoint), read the previous
  documentation, four governance documents and implementation of workspace,
  editor, file/recovery, terminal, tool, simulation and VCD workflows. Added
  a reader index and 12 child guides, including two learning circuits based
  on existing checked-in fixtures, not a new untested HDL library.
- Updated README navigation, historic README notice, TRY_IT, contributor and
  release docs. Source and existing samples unchanged; license and third-party
  terms preserved. The prior [Linux CI sample job](https://github.com/padamatageethasrinivasu137/VerilogIDE/actions/runs/51788103183/job/160103080768)
  at 0904308 passed its six Icarus checks. The manually added MUX exercise and
  truth-table observations are not assertion-based test results. No fresh
  Icarus, Swift or Xcode available locally in this Linux environment.
- Static documentation validation: 173 relative links including 11 Markdown heading anchors resolved against the audited recursive tree plus the proposed documents; 31 external links were not exhaustively live-tested. The baseline native CI step for core/samples/Debug/editor input also reported success (same Actions run, Release step still underway at review). No new Mac or Icarus run claimed locally.
- DOCS-06/07/08 and DOCS-GATE remain open: progressive verified exercises, fresh
  Mac walkthrough, physical keyboard/accessibility, minimum toolchain review,
  actual candidate images and new-user/owner review. The earlier native image
  is explicitly labeled as historical. No site published or release tag.
- Next remains P06 UI acceptance; documentation verification runs independently,
  with no acceptance gates silently closed.

### Session 040 verification follow-up

- [UI-02 implementation 1429e24](https://github.com/padamatageethasrinivasu137/VerilogIDE/commit/1429e24eab9c1eb455aca1b4e4429e0999e2d4f2) and [tested main 6a8f48c](https://github.com/padamatageethasrinivasu137/VerilogIDE/commit/6a8f48c4526ab7692a7bd566e3849e4972e46ca2) have identical ContentView.swift, WorkspaceViews.swift, WorkspacePanelLayout.swift and CoreTests.swift. Two earlier workflows were cancelled by subsequent pushes.
- [Actions run 51789850451](https://github.com/padamatageethasrinivasu137/VerilogIDE/actions/runs/51789850451) passed both unsigned macOS builds, 50 core tests including both Explorer tests, six Icarus fixtures on each platform and 14 native cleanup and editor checks. Physical divider interaction, selection appearance and owner visual acceptance remain open.

## Session 043

2026-12-25 · P06 UI-03 and UI-04 · Parent 2ff3659

- Owner reports UI-02 working. Two screenshots show the Explorer at different widths with the same expanded hierarchy and selected testbench, and the terminal collapsed and open. Relaunch, keyboard and accessibility checks remain separate.
- UI-03 updates CodeEditor and WorkspaceViews with adaptive source, gutter and tab colors, a muted inactive title, bounded filenames, named close buttons and scrolling to the activated document. The existing native text views remain mounted.
- UI-04 updates ContentView, WorkspacePanelLayout and WorkspaceViews. Automatic sizing reserves the eight-point handle and 31 points for editor tabs and separator. A saved positive height takes precedence. Double-click restores automatic sizing. Drag and accessibility adjustments share the same bounds. Primary panel controls announce selection and follow the active panel. Secondary panels remain in the menu.
- CoreTests covers resizing, automatic and saved heights, hidden panels and invalid deltas. EditorRegression checks dark canvas and keyword RGB values, the system light background and primary tab order. Review light/dark and increased contrast, switch among overflow tabs, drag the divider, double-click and reopen the workspace. No release gate advanced.

- [Actions 51801004643](https://github.com/padamatageethasrinivasu137/VerilogIDE/actions/runs/51801004643) passed at [f6f335f](https://github.com/padamatageethasrinivasu137/VerilogIDE/commit/f6f335ff4fb81d635b70dff2b7477ce5eda9434a). Intel macOS passed 52 core tests, six Icarus fixtures, 18 native checks and unsigned Debug and Release builds. Linux passed the sample job. Both panel tests and the four new appearance and tab checks passed. Xcode skipped AppIntents metadata extraction. Actions warned about deprecated Node 20 targets. The probe does not verify gestures, actual tab overflow scrolling, VoiceOver or Apple Silicon behavior.

## Session 044

2026-12-25. Baseline 8ce7d46. The owner reported UI-01 and UI-02 working generally. Screenshots show different Explorer widths, two editor tabs, dark syntax colors, a hidden and visible bottom panel and real pwd output. These observations leave detailed acceptance checks open.

- UI-05 moves status below both columns. Progress covers simulation and waveform launch. Diagnostics and failed runs suppress Ready. Recovery has a separate count and opens the existing review dialog. Skipped records remain available. Same-name recent folders include their parent path.
- The owner's ALU log shows a successful run through 20,480 ns and a separate VCD that preserved the existing file. GTKWave showed four traces for that file. Neither automatic focus nor ALU correctness follows from that evidence. The log now explains that GTKWave may already be visible.
- UI-06 extends CAPTURE_SAMPLE=1 with dark and light 1280×820 and 960×600 content captures using the Problems panel. The original 1140×680 sample remains. The probe resizes a native hosting view without capturing the desktop or starting a shell. Check window chrome, Retina, fullscreen, terminal selection and scrollback, recovery cancellation and narrow layouts separately. No release decision.

[Actions 51807930711](https://github.com/padamatageethasrinivasu137/VerilogIDE/actions/runs/51807930711) passed on [aaa2f8f](https://github.com/padamatageethasrinivasu137/VerilogIDE/commit/aaa2f8fd5e56f5ce4ea53c20bfd7b6c6d0e4b80f). Intel macOS passed 52 core tests, six Icarus samples, 30 native checks including five size checks, and unsigned Debug and Release builds. Linux samples passed. Xcode skipped AppIntents metadata extraction because there is no framework dependency.

Reviewed the five uploaded 1× PNGs. Ready appears below Explorer with position, UTF-8 and Verilog at the opposite edge. The Problems panel stays within the right column in both sizes and appearances. Transparent areas depend on the window background. The captures do not exercise a live shell, recovery prompts, toolbar, Retina or fullscreen. Owner acceptance remains open.

## Session 045

2026-12-25. Baseline 9d9cca4. Owner screenshots show Ready, Recover (2), disambiguated recent folders and a visible GTKWave collision output. The tree still contained timestamped waveforms after Clean. The reason individual files failed eligibility cannot be established from that listing.

- Normal Clean retains its receipt requirement and now points to individual review. Legacy candidates start unchecked. Only selected rows from the original snapshot reach the permanent deletion prompt. Execution still revalidates identity and open files. No automatic adoption by filename.
- Test a real Icarus collision, receipt loss, selective cleanup and replacement after preview. Native checks exercise initially unchecked and independent choices. Manual confirmation and cancellation remain open. No owner files were touched.

[Actions 51811194393](https://github.com/padamatageethasrinivasu137/VerilogIDE/actions/runs/51811194393) passed at [9b32287](https://github.com/padamatageethasrinivasu137/VerilogIDE/commit/9b322872ade7601d3fc0d3a0b2386ecd25ca8f08). Intel macOS passed 53 core tests, six Icarus fixtures, 32 native checks and unsigned Debug and Release builds. Linux samples passed. The collision test confirmed a fresh timestamped output with a valid receipt is eligible. After simulated receipt loss, verified Clean offered nothing, selective review removed only the chosen file and replacement after preview was skipped. Native checkbox checks passed. This does not reproduce the cause on the owner's Mac.


## Session 046

### Continuity and scope

Resumed local main at `3f13b82` with four commits ahead of GitHub `f137340`.
Preserved the local commit graph, working diff and untracked settings source
in a verified, ignored local snapshot before continuing. No project reset or
sample cleanup was used. Test workspaces were independent disposable copies.

The retained checkpoints cover the app icon and package resolution, project
creation, testbench generation, document recovery, per-project activity,
native VCD preview and safer external viewing. `6439501` adds Settings,
workspace and editor refinements, exact search selection, focus fixes,
file safety checks, runtime failure recognition, compile/runtime options,
RTL exercises and local packaging checks. The suite now tests all five
exercises through the native controller as well as through the CLI.

### Local results

Apple Silicon, macOS 27.2.1, Xcode 27.2, Swift 6.4.2, Icarus/VVP 13.0
and GTKWave 3.4.0. See [reproduction steps](TESTING.md). Logs remain local
under `build/`. Suites share cases and must be counted separately.

| Entry point | Result | Evidence |
| --- | --- | --- |
| `CAPTURE_SAMPLE=1 Scripts/test_all.sh` | 67 core tests, zero failures. Eleven sample checks passed. Debug succeeded. 109 native checks passed. | `delivery-debug.log` |
| `Scripts/verify_terminal.sh` | 167 checks passed, completion marker present | `delivery-terminal2.log` |
| `VERIFY_GTKWAVE=1 Scripts/verify_terminal.sh` | 189 checks passed, completion marker present | `delivery-gtk2.log` |
| `Scripts/build_app.sh` | Release succeeded. Strict deep verification and both license comparisons passed. | `product-final.log` |

One repeat foreground test failed before GTKWave launched. The shell
received `oprintf` in place of `printf`, so the expected directory marker
was absent. The origin of the extra letter was not determined. Restricted
unintended typing into the temporary live PTYs during that pane test and
reran both interactive suites without changing their assertions. This last
test-only guard has no application or editor-only code path.

Xcode listed both CPU destinations and selected arm64. The metadata step
skipped AppIntents extraction. The editor-only host printed a macOS
extension permission warning. Its assertions and captures completed.
CI results are separate from these local results.

### Coverage and manual observations

- Native document probes exercised immediate save on Run, CRLF bytes,
  save failures, conflicting external changes, cancel/restore/discard,
  snapshots, nested roots, rename and moves with unsaved edits,
  duplicate/delete confirmation and changed-buffer refusal.
  CLEAN-06 began with three unchecked dumps. Cancel preserved all three.
  Confirming one selected dump removed exactly that dump.
- Icarus tests include language modes, explicit configuration, quoted
  paths, includes, defines, package ordering, plusargs, missing dumps,
  timeout, cancellation, zero-exit runtime errors and a real invalid compile.
  A background result stayed with its originating project. Self-checks
  cover half/full adders, multiple files, a parameterized counter,
  overlapping sequence detection and all 1,024 ALU vectors.
- VCD tests exercise time zero, aliases, nested scopes, same-tick updates,
  binary/hex/signed/unsigned formats, x/z, malformed input, cancellation,
  preview limits and a header exceeding 8 MiB. The external test checked
  foreground reuse after a rerun, fresh native end time, warning, close,
  reopen and two distinct VCDs. No abnormal viewer exit was observed in
  the successful safe-path checks.
- The reported crash occurred in an external GTKWave process launched by
  a temporary Python verification probe. The stack involved
  `gw_time_range_get_end` and `reload_into_new_context_2`. The IDE avoids
  remote reload, reports stale views and supports fresh launch after
  closing the old viewer. The external fault itself is unresolved.
- Reviewed [workspace](docs/sample-workspace.png) and [trace](docs/sample-trace.png)
  content captures, light/dark workspace layouts at 960×600 and 1280×820,
  and Settings panes at 650×540. Adjusted light syntax ink and divider
  background. Tested all eight syntax categories against both canvases.
  Live interaction used macOS accessibility controls and an installed
  window screenshot with the ALU, toolbar, Explorer and search selection.
- Separate test app identity isolated preference edits. Checked all five
  Settings tabs, the three Simulation sections, tool detection, terminal
  split and close, both dividers, project search, arrow navigation and
  palette focus. Relaunch retained the light theme, three-column indent,
  wrap off, `+SEED=42` project override, saved tab at line 6 column 42,
  Explorer width 309 and panel height 278. Behavior enabled automatic
  native traces. The pre-install signed candidate ran the counter, printed
  `PASS counter` and showed q = 2 at tick 30,000 with 1 ps ticks.
- Manually exercised the installed binary with a disposable ALU via launch
  arguments. It found one testbench and printed `PASS alu`. Search found
  `case (op)` in two files. An edit to `case (missing_op)` caused two
  diagnostics at line 4. Problems went to that line and Signals marked the
  earlier VCD as previous. Undo, Save and rerun cleared the errors and
  restored a passing result. Compared the edited file with the fixture.

### Installation

Verified a ZIP extraction against the original app, staged a signed copy
on the same volume, checked identity and file contents, then exchanged
the two bundles atomically with the app stopped. Kept the archive and
original outside Applications. The installed executable SHA-256 is
`ec4303f042acada7f9ed2e564c68abaf60a490d9bcc35f2b7213657ae60bc715`.
The installed tree matched the tested candidate and contained both MIT
notices, icons and no sample workspace. The SwiftTerm license matched
the resolved checkout. The executable links system libraries and embeds
no third-party tool executables. Only `/Applications/VerilogIDE.app`
remained registered after scoped cleanup. Normal relaunch reported Ready.
Pre-existing recovery snapshots were left untouched and compared by hash.

### Open acceptance and limits

- Owner sign-off, a clean account and checkout walkthrough, oldest supported
  macOS/Xcode, Intel desktop interaction, full-screen and multiple displays,
  all keyboard layouts/input methods, physical shortcuts, VoiceOver and
  high-contrast review remain open.
- No exhaustive manual pass over context menus, Finder drag/drop and Trash
  recovery, external media, network shares, denied permissions, protected
  locations, concurrent editors, real forced exit during writes, migration
  from every old project or every settings combination. Tool installation,
  missing-tool setup and every shell/font preference were not tried live.
  No actual user project was used for destructive checks.
- Project indexing is heuristic. Icarus controls SystemVerilog support.
  Arbitrary simulator output can escape failure detection. Native preview
  stops at 100,000 changes or 4 MiB of value text. Header and token limits
  apply. Multi-gigabyte traces, long-duration stress, alternate GTKWave
  versions, detached launchers and external viewer pixel-level zoom
  remain unverified. GTKWave receives at most 400 selected signals.
- No FPGA or ASIC implementation flow, distribution signing, notarization,
  release publication or version tag. See the [full ledger](checklist.md)
  for remaining feature-level checks. Historical unchecked items are not
  evidence that a feature is absent or that it passed.

## Session 047

### Hosted verification follow-up

The [Intel workflow for b127e9b](https://github.com/padamatageethasrinivasu137/VerilogIDE/actions/runs/52234277826)
passed Linux samples, 67 Mac core tests, eleven Mac sample checks and the
Debug build. GitHub cancelled the job at its 30-minute limit with the
native probe running. No output identified the pending check. That run
did not reach the hosted Release build.

Both test modes now use LaunchServices, stream progress on CI, fail after
180 seconds in the running test executable and require a completion marker.
Local profiling of an intermediate version found the native simulation
blocked in Foundation while reading the working directory during process
setup. The host now works with scratch copies of the HDL and exports only
generated captures. The original GitHub timeout had insufficient logs to
attribute it to the same cause. The default runner now matches the Apple
Silicon development machine. The Intel runner remains selectable.

The source and signed binary of the installed application are unchanged.
The follow-up also corrects obsolete descriptions of the editor host,
Explorer key routing, starter project and self-checking exercises.

The revised native editor probe passed 109 checks twice locally, once
in isolation and once in the complete Debug workflow with CI streaming.
The second run also passed all 67 core tests, eleven sample checks and
the Debug build. See local logs `host-probe.log` and `host-debug.log`.

The [Apple Silicon follow-up](https://github.com/padamatageethasrinivasu137/VerilogIDE/actions/runs/52276114557)
passed Linux samples, Mac core, samples, Debug and the native controller
cases, including all five self-checking exercises. Its first workspace
capture failed the content-size check. The test window now allows content
larger than the available desktop and logs the actual bounds and scale.
The size checks remain in place. The probe also checks each exported
bitmap against the backing pixel dimensions. All 109 checks passed
locally with this change. Reviewed the light, dark and trace captures.
The revised launcher also passed the terminal (167) and GTKWave (189)
suites locally. See `host-terminal.log` and `host-gtk.log`.

In a separate app identity, New Project created a SystemVerilog design,
testbench and README. The generated gate test passed all four input
combinations and produced a 40 ns trace. A new terminal used the selected
Bash shell in the project. The scrollback control showed 2,000 lines and
the Find popover opened and dismissed. Exact scrollback eviction and
visual highlighting of matches still need a separate check.

## Session 048

The workspace resumed clean at `f9d7ab7`. That checkpoint added document
types, protection for deferred workspace restoration, GTKWave warnings
across project switches and native Settings tests. Version 1.1 updates
the bundle version and onboarding guides. No release, tag or license change.

### Verification on Apple Silicon

macOS 27.2.1, Xcode 27.3, Swift 6.4.4, Icarus 13.0. Counts overlap.
Reproduce with [the verification instructions](TESTING.md).

| Check | Observed result |
| --- | --- |
| Core, HDL and Debug | 67 tests with zero failures, 11 samples passed, Debug succeeded |
| Editor, document, project and Settings checks with captures | 128 passed |
| Terminal and workspace | 186 passed |
| Terminal, workspace and real GTKWave | 213 passed |
| Workspace alone with real GTKWave | 50 passed using the compiled test host |
| Release | Build, document metadata, deep signature and both bundled license checks passed |

The prior attempt to compile the workspace check on its own lacked the core
module. The project script links the Xcode objects and ran it successfully.
Xcode emitted a CoreDevice plug-in and outdated iOS simulator warning,
plus skipped AppIntents metadata extraction. Both macOS builds succeeded.
Mobile simulator setup was outside scope.

- Reproduced a missing GTKWave warning after switching projects during a
  rerun. The test now confirms the warning on return, no change to the
  foreground project, a fresh native trace, reuse of the tracked viewer,
  and notice removal after closing and rereading. No live reload is requested.
- Verified scrollback eviction at 1,000 and 2,000 lines plus the screen,
  shell selection, compiler path reset, explicit top and plusargs, waveform
  folder, disk-only running, automatic Problems and Trace behavior.
- A temporary Xcode UI test for the prior version launched the wrong app
  and later hit a restricted temporary path and an undeclared file type.
  Restored the affected test session entry from its baseline. The final
  check used explicit bundle paths and inspected the running executables.
  Direct SystemVerilog open worked. The sandboxed retest is recorded below.
- Manually ran the signed candidate with a private counter copy. The console
  reported `PASS counter` and Signals displayed 10 declarations through
  120,000 ticks at 1 ps. The documented shell example passed independently.
- Verified an extraction of the previous installation, exchanged app bundles
  atomically and compared the installed tree to the verified candidate.
  Ran the installed app on a temporary ALU testbench. All 1,024 vectors passed.
  Signals showed the waveform and the Simulation settings showed the correct
  project, compile/runtime limits and behavior switches. Checked recovery hashes.
- Local executable SHA-256 is
  `3b2780c5780f4b7f4fb89bff490271174aa0af7152ee9b80a6259b90c904295b`.
  This is an arm64 ad-hoc signed build. Logs are local under `build/v1.1`.
  The [preceding hosted run](https://github.com/padamatageethasrinivasu137/VerilogIDE/actions/runs/52302198126)
  passed Linux samples but never obtained a macOS runner.

### Installed app and new-user follow-up

- Built and signed a fresh clone of [a1d8916](https://github.com/padamatageethasrinivasu137/VerilogIDE/commit/a1d8916139b264d07a92e606c63316f66f694171)
  following the README on the configured Mac. The checkout stayed clean.
- Repeated the temporary Xcode UI test with a sandboxed runner and
  `NSWorkspace` targeting the installed 1.1 bundle. It opened a private
  `.sv` testbench, ran ⌘R, verified the VCD scope and tick 11, compared
  the unchanged source and quit normally. One test passed with no failures.
  The capture showed `PASS smoke` and GTKWave in front. The earlier
  counter and ALU checks covered native traces. Other callers and the full
  file association matrix remain unverified.
- Rechecked the signature, executable hash, registrations, app preferences
  and two recovery files after removing test products and build caches.
  Retained a verified installation backup outside Applications.

The broader platform, accessibility, long-duration, external-viewer, migration,
permission and owner checks in [Session 046](#session-046) and the
[acceptance ledger](checklist.md) remain open unless covered above.

### Hosted dialog investigation

The [Intel run on a1d8916](https://github.com/padamatageethasrinivasu137/VerilogIDE/actions/runs/52345187243)
passed the core and HDL tests and built Debug. The native probe confirmed
foreground focus, then timed out after announcing the legacy file picker.
The host now polls common and modal run-loop modes, logs visibility and
guards against reentrant clicks. It still checks all three initial checkbox
states, the selected file, cancellation and exact deletion. The CI editor
host attempts a stack sample during a prolonged stall.

The local CI-mode repeat passed 67 core tests, 11 HDL samples and 128
editor checks. The terminal run passed 186 checks. Another application
took focus during the next terminal assertion. An unchanged repeat with
GTKWave passed all 213 checks. These changes affect the test host only.
