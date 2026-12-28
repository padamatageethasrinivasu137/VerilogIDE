# VerilogIDE — implementation and acceptance checklist

Baseline: 840a338, 2026-12-13. P00–P02 acceptance pending. P03–P05 have partial native coverage. P06 integration underway. IDs are stable; do not check an item without linked evidence in [report.md](report.md). Existing code is not equivalent to verified completion. P0 = safety/release blocker; P1 = required functionality/polish. All items below are required for v1 unless owner explicitly changes scope. Phase acceptance requires every required item in that phase; mark environment-blocked items with an evidence note, not a check.

## P00 — baseline and scope
- [x] BASE-01 Owner's Mac integration commit 840a338 verified on main.
- [x] BASE-02 Owner authorized direct main development instead of a separate branch; planning HEAD e031a37 verified.
- [x] BASE-03 Restore ignore protections (secrets, keys, backups, build outputs); keep local sample history out of commits.
- [x] BASE-04 Correct sample mux2 path; run verification in isolated temporary copies, without modifying user samples.
- [x] BASE-05 Run core tests, sample verification and native Xcode Debug build; record OS, Swift/Xcode and tool versions.
- [x] BASE-06 Add reproducible macOS CI/build/test scripts and document actual requirements. Workflow passed at 02891c4 and 0b68c78; see report.
- [ ] SCOPE-01 Remove FPGA-only visible toolbar, commands, menu, palette, sheets, settings, panels and shortcuts; no automatic FPGA tool discovery in v1.
- [ ] SCOPE-02 Verify shared core functionality and preserve legacy FPGA data/code without activating FPGA workflows.
- [ ] P00-GATE Record baseline and scope verification.

## P01 — document and filesystem safety
- [ ] DOC-01 Save/Save All return actionable results; failure does not close tab/project/window or start run (P0). Implemented save/close/run guards; Mac tests pending.
- [ ] DOC-02 Dirty close, project close, window close and app quit offer Save/Discard/Cancel, including multiple tabs (P0).
- [ ] DOC-03 Byte-baseline conflict protection and explicit Save As/Reload implemented; Mac tests pending. External changes to clean docs reload; dirty docs conflict prompt with Reload/Keep or Save As; no silent overwrite (P0).
- [ ] DOC-04 Missing/deleted file recovery and Save As preserve dirty text; encoding/newlines preserved, atomic writes.
- [ ] DOC-05 Immediate buffer synchronization before save/run; rapid type-save/tab-switch regression.
- [ ] FS-01 Validated file/folder creation: Verilog, SV, testbench, header, arbitrary text and nested folder; collisions and invalid names rejected.
- [ ] FS-02 Rename, case-only rename, duplicate, move, copy/cut/paste, drag/drop and explicit external import.
- [ ] FS-03 Trash by default; permanent delete only explicit confirmation; dirty descendants and exact path matches tested (P0).
- [ ] FS-04 Canonical path/component checks, symlink safety, root protection, multi-root and nested-root targeting (P0).
- [ ] FS-05 Monitor editor, terminal and Finder changes while active; coalesce watcher events and preserve sidebar expansion/selection.
- [ ] FS-06 Lazy/deep folder tree, large directory responsiveness, hidden-file toggle, binary/large-file handling.
- [ ] FS-07 Reveal in Finder, Open Terminal Here; ordinary file selection does not change terminal/focus.
- [ ] FS-08 Restore recent folders/workspaces; selection/active project and documents remain consistent after file operations.
- [ ] P01-GATE Filesystem/document tests including failed write, external conflict, rename, deletion and app close.

## P02 — production editor
- [ ] ED-01 Consolidated live wrapper into CodeEditor.swift; removed obsolete uncompiled find copy. Native verification pending. One compiled authoritative native editor and one find engine; no duplicate symbols or dead parallel editor.
- [ ] ED-02 Open/edit/render text correctly in actual macOS window, light/dark, resize and fullscreen.
- [ ] ED-03 Integrated ruler and live cursor status; UTF-16 line-map regression added. Native line-number gutter and accurate line/column status, including Unicode/CRLF.
- [ ] ED-04 Correct Verilog/SystemVerilog syntax highlighting for comments, strings, numbers, keywords, directives and plain text fallback.
- [ ] ED-05 Kept per-tab native editor mounted with independent UndoManager; Mac acceptance pending. Native caret, selection, clipboard, undo/redo; preserve each tab's undo/cursor/selection/scroll and document identity.
- [ ] ED-06 Indentation, outdent, auto-indent, bracket matching, comments, line move/duplicate and keyword/module completion.
- [ ] ED-07 Find next/previous, replace/replace all, valid undo and no stale query state.
- [ ] ED-08 Go-to-line, file search and diagnostics jump to correct source range (including final empty line).
- [ ] ED-09 Horizontal scrolling/wrap preference, font resizing, tabs and large-file rendering performance.
- [ ] ED-10 Focus/shortcuts correct when switching editor, sidebar, terminal, find bar and sheets.
- [ ] FS-09 Sidebar selection does not publish during SwiftUI outline updates; owner runtime breakpoint retest, rapid selection and programmatic rename/delete selection regression (P0).
- [ ] ED-11 P0 blank editor with line numbers: run isolated rendering experiments E01–E08, record actual visibility and layout snapshots on owner Mac; identify root cause and regression before production fix.
- [ ] P02-GATE Actual editor UI verification + regression tests, including prior blank-editor failure.

## P03 — native terminal
- [x] TERM-01 SwiftTerm v1.10.1 (5c83a9d) pinned, built and bundled license compared. Session 035.
- [x] TERM-02 Configured login shell, cwd, session identity, launch and exit errors verified in session 035.
- [x] TERM-03 Session 035 verified ANSI 16/256/truecolor, cursor, erase, scroll region, alternate screen and interactive programs with xterm-256color.
- [x] TERM-04 Session 035 verified split UTF-8, combining/wide cells, bracketed paste, ordered writes larger than PTY capacity and bounded history.
- [ ] TERM-05 Owned child monitor, ordered DispatchIO and guarded close implemented; lifecycle regression and runtime checks pending. Resize/SIGWINCH, Ctrl-C/Ctrl-D, job control, cleanup/reap on close/quit; no duplicate termination (P0).
- [ ] TERM-06 Native selection/copy/paste, find, scrollback and clear; preserve scroll while reading historical output.
- [ ] TERM-07 Multiple tabs/split panes, focused-session routing, shortcuts and independent working directories.
- [x] TERM-08 Session 035 exercised zsh, Python REPL, Git, Vim, system nano (Pico), top, pipelines and high-volume output on macOS.
- [ ] P03-GATE PTY/emulation regression tests and real Mac terminal acceptance.

## P04 — simulation and waveforms
- [ ] SIM-01 Locate Icarus and vvp on Apple Silicon/Intel PATH or override; graceful missing-tool guidance.
- [ ] SIM-02 Project-scoped settings, automatic and explicit top, no TB, multiple TBs and ordered sources. Owner mux2 passed. Session 036 core settings, order and real compilation passed. Selection UI and broader dependency cases pending.
- [ ] SIM-03 Includes, packages, defines, quoted flags, paths with spaces and Verilog/SV compile modes tested. Session 036 includes, defines, quotes and spaced paths exercised with real SV. Package combinations and mode matrix pending.
- [ ] SIM-04 Immutable project/run identity; save success or explicit saved-disk run policy; no run on failed save (P0). Session 036 verified a conflicting save aborts Run with unchanged history and waveform.
- [ ] SIM-05 Stop during indexing/planning/compile/run, timeout, launch failure and rapid rerun; no stale callbacks (P0). Session 036 passed pre-launch cancellation, live Stop, timeout and rerun. Index traversal still finishes before returning.
- [ ] SIM-06 Bounded live output and diagnostics with correct source location; distinguish compile/runtime/assertion outcomes. Session 036 tested capture bounds and syntax diagnostics. Marker review pending.
- [ ] SIM-07 Testbench generation and wrapper never modify existing source; output paths safe, isolated and recorded. Session 036 verified wrapper, testbench bytes, failed runs and collisions. Persistent ownership pending.
- [ ] SIM-08 Project switch mid-run cannot redirect log/history/results; generated tree refresh reliable.
- [ ] WAVE-01 Validate VCD, handle missing/invalid/time-zero/large headers, signal metadata and ordering. Session 036 real time-zero and nested VCD passed.
- [ ] WAVE-02 Reliable GTKWave launch/save config and zoom, optional dependency; helpful manual open if absent. P00 owner GTKWave retest passed: four ordered signals displayed, full 0–165 ns range. Failure-path CI regression and broader coverage pending.
- [ ] WAVE-03 Old waveform distinct from current run; no stale success after fail, stop or clean. Session 036 verified prior label after failed save and reset after confirmed Clean.
- [ ] WAVE-04 One viewer per canonical VCD path across source/testbench tabs and reruns; safe foreground activation, stale notice and close/reopen, different VCDs independent, closed viewer reopened. Owner confirms duplicate prevention; native foreground activation fix implemented; owner confirms foreground activation works; automatic reload remains unacknowledged.
- [ ] WAVE-05 Default full-range Zoom Fit on opening; generated save-file fallback for affected GTKWave builds, owner retest pending.
- [ ] P04-GATE Actual Icarus regression scenarios (valid, invalid, missing/multiple TB, wrapper, timeout, stop, spaces, SV).

## P05 — generated artifact cleanup
- [ ] CLEAN-01 Manifest or proven owned run directory for every generated artifact; safe bounded retention. Session 037 verified local receipts and opt-in retention of ten builds. Unclassified runtime files and viewer controls excluded.
- [ ] CLEAN-02 Clean toolbar/menu/palette share one service; no FPGA behavior; preview/count/confirmation where appropriate. Native coordinator and preview passed. Legacy review moved to a separate Build action.
- [ ] CLEAN-03 Preserve source, headers, README, user VCD/GTKW, unknown a.out, unknown directories, git and external paths (P0). Session 037 preserved a copied valid VCD and forged project manifest.
- [ ] CLEAN-04 Symlink/path traversal tests, active-run lock, partial failure reporting and idempotent cleanup (P0). Tested lock contention, stale previews, directory swaps, hard links and repeated Clean.
- [ ] CLEAN-05 Remove only owned simulation binaries, VCD, wrapper, GTKWave config and temp files; update explorer and waveform state. Native waveform reset and history preservation passed. Owner and external-tool review pending.
- [ ] P05-GATE Ownership and destructive regression tests on temp fixtures; no user files harmed.

## P06 — owner-approved UI
- [ ] UI-01 Native traffic lights, compact title/toolbar with Run, Stop, Waveform, Clean; real button states and actions. [Session 039](report.md#session-039) compacted the toolbar and aligned Build commands. Owner reports general success. Detailed layout and keyboard review pending.
- [ ] UI-02 Full-height EXPLORER sidebar with approximately 26% reference width, hierarchy, muted blue selection and resizable width. [Session 040](report.md#session-040) adds automatic sizing and a heading. Owner confirms Explorer operation at two widths. Detailed persistence and accessibility review remains open.
- [ ] UI-03 Active editor tabs with blue top accent; native monospaced code, line gutter and reference dark palette. [Session 043](report.md#session-043) adds adaptive colors and active tab scrolling. Visual acceptance pending.
- [ ] UI-04 Shared persisted panel height, bounded drag layout, fixed-height tab/action headers and blue active underline implemented; [Session 043](report.md#session-043) adds automatic height and active panel scrolling. Owner tab-switch/resize acceptance pending.
- [ ] UI-05 Near-black terminal, real prompt/output, native selection; full-width status bar with live Ready/error/busy and Ln/Col/encoding/language. [Session 044](report.md#session-044) adds the shared status row and recovery action. Native selection and status transitions need owner review.
- [ ] UI-06 Actual screenshots at reference-like 1280×820, minimum 960×600, Retina, resize, fullscreen, light/dark; owner visual acceptance. [Session 044](report.md#session-044) adds a resized AppKit content capture matrix. Window chrome, Retina and fullscreen remain manual.
- [ ] INT-01 Menu/shortcut/focus integration; accessibility labels, keyboard navigation, readable contrast.
- [ ] INT-02 End-to-end create/edit/save/run/diagnose/waveform/terminal/clean/reopen and workspace restoration.
- [ ] P06-GATE Owner reference and integrated workflow verified.

## P07 — release
- [x] REL-01 Core suite, sample script and real simulation integration passed on macOS. See [Session 046](report.md#session-046).
- [ ] REL-02 Xcode Debug and Release builds pass; native UI acceptance evidence recorded at tested SHA.
- [ ] REL-03 Clean install/update, first launch, missing tools, permissions, quit/relaunch and recovery tested; README updated.
- [ ] REL-04 All P0/P1 defects closed with evidence or owner-approved non-blocking exceptions; no data-loss exception.
- [ ] REL-05 Review source diff, dependencies/licenses and distribution/signing requirements; no local artifacts/secrets.
- [ ] REL-06 Owner approves actual app and screenshots; reviewed merge and v1.0.0 tag after approval only.
- [ ] P07-GATE Release complete and final report published.

Next work is P06 integration and pending native checks. SCOPE-01/02 and P00 remain open. Do not check later gates without evidence.

- [ ] ED-12 Independent AppKit gutter E09/E10 owner screenshots confirm visible code + line numbers, new lines and initial syntax colors. Shared implementation promoted to production; production scroll/edit/wrap/resize, live highlighting and tab tests pending.

- [ ] TERM-09 SwiftTerm delegate concurrency compatibility: explicit nonisolated witnesses, main-actor value-only bridge; focused Swift 6 probe passed, native warning and terminal behavior retest pending.

- [ ] UI-07 Status bar separate from panel viewport; final simulation log row visible; verify narrow/wide windows, collapse/reopen, all seven panel tabs and terminal pane resize.

- [ ] FS-10 Sidebar keyboard Rename/Trash/Permanent Delete confirmation outside view update; verify runtime breakpoint, dialog cancellation, rapid selection, and no duplicate dialog (P0).

- [ ] FS-11 Explorer updates immediately after nested file/folder rename, move, create, delete and external refresh; immutable structural snapshots and flat visible-row projection implemented; core regression added, native acceptance pending.

- [ ] FS-12 Collision-safe transfer core integrated: keep-both copies, no-replace moves, case-only rename with rollback; regression added, runtime validation pending. Clipboard/multi-selection follow-up pending.

- [ ] FS-13 Native file URL clipboard, explicit in-app cut/paste, multi-selection, batch duplicate/delete and deferred focused keyboard actions implemented. Verify Finder copy both ways, shortcuts, dirty delete cancellation, stale cut identity, multi-root selection and partial failures on Mac.

- [ ] FS-14 Lazy expanded-directory snapshots, deep navigation, persisted hidden-file toggle and non-traversing symbolic-link rows implemented; test deep/hidden/collapse and watcher behavior on Mac. Generated build directories remain excluded. Large single-directory enumeration remains synchronous.

- [ ] UI-08 Window-level stationary toolbar, independent clipped/resizable explorer, remembered sidebar visibility/width and collapse animation; verify traffic lights/buttons stable and editor/terminal state retained.
- [ ] FS-15 Actual explorer first-responder shortcut routing (Return, Cmd+C/X/V/D/A, Cmd-Delete, Cmd-Option-Delete), no automatic editor focus theft on sidebar selection, modal/hidden/other responder pass-through; core decoding regression added, native acceptance pending.

- [ ] DOC-06 Crash/forced-stop recovery snapshots in private Application Support, explicit restore, preserved byte baseline, save/discard cleanup, and error indicator. Owner confirms UI-107/FS-107 behavior works; expanded acceptance matrix remains open. Recovery coalescing interval 0.5s; 14 focused Linux recovery-store assertions passed; native forced-stop/relaunch and conflict tests pending.

- [ ] FS-16 Swift 6 event monitor compatibility: return Sendable Bool from main-actor bridge, preserve original event or nil in synchronous callback. Focused Swift 6 strict concurrency probe passed; native SDK warning and keyboard retest pending.

- [ ] ED-13 Diagnostic navigation, reload and selection cursor publication deferred/coalesced outside SwiftUI view updates; synchronous document text binding preserved. Six focused mock scheduler assertions passed; native failed-build/diagnostic navigation and Save/Run regression pending.

- [ ] ED-14 HDL bracket matching and native single-key pairing/wrapping/closer skip; bounded UTF-16 lexical index ignores strings/comments/escaped identifiers. Core regressions added; native input, undo, visual underline, find coexistence and large-file behavior pending.
ED-13 owner confirms missing-module error now displays without prior pause; CI 49233947317 passed. Broader cursor/reload and Save/Run regression remains open.

ED-14 focused Linux Swift 6.2.1 strict-concurrency probe: 18 assertions passed; native CI and owner acceptance remain pending.

ED-14 owner reports bracket editing works; native CI run 49235329749 completed successfully. The TPC diagnostic pause resumed normally, but its stack was not captured; root cause remains unconfirmed.
- [ ] ED-15 Smart HDL Return indentation, leading closer dedent on Return/Space, conservative block completion at EOF or before a distinct enclosing closer, native line commands with CRLF/final-line regression tests. Native acceptance pending.
- [ ] ED-16 Native Ctrl+Space lexical identifier/project module completion and F12/Cmd+Option+G unique module navigation; bounded project scan overlays open buffers. No full semantic parser; native acceptance pending.

ED-16 added lexical ANSI/simple non-ANSI port lists and contextual named-port completion for uniquely resolved simple/parameterized module instances. Native completion popup acceptance pending.

ED-15/16 focused Linux Swift 6.2.1 probe compiled exact final core/dependency blobs with strict concurrency and warnings as errors: 36 assertions, zero failures. Native CI/UI verification pending; phase gates unchanged.

ED-15/16 CI run 49238176466 completed successfully; owner requested continuation, detailed native acceptance still pending.
- [ ] ED-17 Find/replace snapshot safety, literal case/whole-identifier options, bounded matches, current selection navigation, replacement refresh, inactive command discard and go-to-line implemented. 10 focused core assertions passed; native undo/focus and search UI acceptance pending.

- [ ] ED-18 Fix native build actor-isolated Find/Replace engine initialization. CI 49280821703 failed at CodeEditor.swift:435:26; 32 core tests and six samples passed. Explicit nonisolated value-only initializer added; engine operations remain MainActor. Linux Swift 5/6 language-mode probe passed; native rebuild pending.

- [ ] ED-19 Resolve all four remaining Find/Replace actor-isolation call sites under the owner SDK. Supersedes ED-18 initializer-only approach. Per-editor engine follows existing synchronous main-queue ownership, enforced at discardCommands/update/render. Focused Swift 5/6 strict concurrency mock passed all four call shapes; intentional off-main mutation rejected. Native build pending.

- [ ] ED-20 Immediate closing-keyword alignment on final direct keystroke; use matching opening block's indentation, preserve cursor and existing suffix; existing Space/Return fallback retained. Regression fixtures added. Owner visual verification pending.
- [ ] UI-09 Reduce production editor horizontal inset (12 to 2 pt), fragment padding (2 pt), gutter label right padding (8 to 5 pt). Gutter width 48 pt and vertical inset preserved. Native visual verification pending.

ED-20 extracted-method Linux Swift 6 strict concurrency probe: 31 assertions, zero failures; actual native keyboard, undo and UI-09 spacing verification pending.

ED-19 native macOS CI run 49567300472 completed successfully. Owner confirms immediate dedent and reduced ruler spacing working at 6746184; broader undo/nested lexical acceptance remains open.
- [ ] ED-21 Editor performance: shared immutable production line map, streaming UTF-16 scan, no redundant gutter invalidation on unrelated updates, cached find paint, bounded syntax coloring with explicit large-document indication. Core regression added; macOS UI stress and native CI pending.

ED-21 exact core blob 57a1b9a4e2b544d36b1cd20438107a54e19e913d verified against Linux Swift 6 strict-concurrency probe: 2403 documents, 12018 assertions passed. Native redraw, large-document responsiveness and find/undo retest remain pending.

- [ ] CLEAN-06 Owner 8085 project cleanup hotfix (P05 brought forward): recognizable Icarus executables, IDE zoom/save files, reviewed Icarus waveforms, marked scripts, known generated build files, empty nested output folders; full confirmation preview, open-document protection, no recursive deletion, descriptor-relative no-follow path traversal, identity revalidation and partial results. Disabled unsafe automatic directory retention. 32 focused Linux checks passed; native CI and owner review pending. Complete manifest/retention, external-run coordination and P05 acceptance remain open.

CLEAN-06 sessions 034 and 036 passed temporary Icarus regressions and native busy, preview, Cancel, confirm and repeat checks. External-run coordination, owner acceptance and CLEAN-01 remain open.

TERM-05/06/07/09 session 035 implemented and exercised the native host with 57 passing checks. Both build configurations passed without Swift warnings. Actual app quit, physical clipboard, divider dragging, menu dispatch, selection during live output and owner acceptance remain open. No phase gate closed.

Session 036 — P04 implemented and unit tested in part. Debug and Release built. Native temporary-project checks verified Icarus rerun, GTKWave reuse and foreground PID, preservation of custom files, Save failure and Clean. Viewer content reload, zoom, project switching and owner acceptance remain pending.

## Session 038 — editor input and release preparation

- [x] ED-22a Production editor key-event regression and Unicode preservation passed on Intel macOS at ee36f0d. See [session 038](report.md).
- [ ] ED-22 Verify straight quote entry on a Mac with system smart quotes enabled, including tab changes, save/reopen, paste and undo. See [manual steps](CONTRIBUTING.md#before-proposing-a-change).
- [x] BASE-107 Intel runner completed the native CI workflow at ee36f0d. Reviewed the generated sample image. See [session 038](report.md). Owner review and Apple Silicon checks remain separate.
- [ ] REL-05/06 Review the [candidate checklist](docs/RELEASE.md) and [development notes](docs/RELEASE_NOTES.md). At session 038, licensing, owner visual review and tagging were pending; see session 041 for the subsequent licensing decision.

## Session 041 — licensing

- [x] REL-05a Owner authorized MIT for original code, audited current repository dependencies, verified pinned SwiftTerm notice matches upstream, and documented external tools and scope. See [third-party audit](THIRD_PARTY_NOTICES.md).
- [ ] REL-05b Verify both notices in an actual candidate application, review resolved/embedded dependencies, source/assets and distribution/signing requirements. REL-05 and REL-06 remain open.

## Documentation phase — DOCS

- [x] DOCS-01 Current main and implementation reviewed; prior test evidence recorded.
- [x] DOCS-02 Installation and quick-start draft with isolated existing fixture instructions.
- [x] DOCS-03 Workspace, editor, file operations, settings and focus-aware keyboard draft.
- [x] DOCS-04 Simulation, VCD, troubleshooting, FAQ and two existing CI-checked circuit fixtures; manual expected truth tables distinguished from assertions.
- [x] DOCS-05 Developer guide, index, README/contribution/release navigation and relative link/anchor verification.
- [x] DOCS-06 Expand progressive tutorials with assertion-based tests and CI. Five [self-checking exercises](docs/tutorials/basic-circuits.md) passed in the command line and native controller suites. See [Session 047](report.md#session-047).
- [ ] DOCS-07 Candidate Mac beginner walkthrough, minimum toolchain, physical shortcuts/accessibility and final screenshots.
- [ ] DOCS-08 New-user/owner documentation review and decide on searchable site.
- [ ] DOCS-GATE Accepted documentation for stable release; P06/P07 gates unchanged.

### Session 045 follow-up

- [x] CLEAN-06. On a disposable copy with an original dump and two timestamped dumps, check that legacy review starts empty. Select one, cancel confirmation and verify all three survive. Repeat and confirm only that one disappears. See [Session 045](report.md#session-045) and [Session 046](report.md#session-046).

### Session 046 — verified subsets

[Evidence and exceptions](report.md#session-046) · [Repeat the checks](TESTING.md)

- [x] Run five disposable RTL exercises through both Icarus and the native controller.
- [x] Check zero-exit runtime errors, explicit settings, recovery conflicts, moving dirty documents and protected deletion.
- [x] Verify keyboard entry focus, folder arrows, Settings persistence and numeric cursor values in the running app.
- [x] Verify real GTKWave launch, focus, stale notification, clean reopen and separate files without requesting reload.
- [ ] Complete the remaining owner, accessibility, physical shortcut, fresh-install and platform checks. The earlier phase gates remain in force.

### Session 048 — version 1.1

[Results and remaining checks](report.md#session-048)

- [x] Verify pending recovery preserves the previous session after an empty launch or standalone document.
- [x] Exercise both scrollback limits, shell changes, manual compiler path reset and simulation preference routing.
- [x] Confirm a background rerun retains the viewer notice on the originating project and reread clears it after close.
- [x] Run the signed counter candidate and the installed ALU, comparing the app bundles and signatures.
- [x] Open a SystemVerilog testbench from a sandboxed Xcode UI runner in the installed 1.1 app, run it and inspect the VCD and unchanged source.
- [x] Build and verify a fresh clone using the README on the configured Mac.
- [ ] Check the remaining file associations, clean account, platforms and owner acceptance.
