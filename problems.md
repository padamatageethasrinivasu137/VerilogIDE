# VerilogIDE — defect and risk register

## Version 1.1 follow-up

[Session 048](report.md#session-048) records the project-switch GTKWave
warning fix, recovery protection, file-type registrations and local results.
A detached GTKWave launcher can outlive process tracking. Native VCD preview
remains the safest way to inspect a rerun. The standalone Xcode UI runner
has not repeated the external document-open check after the declaration fix.

## Session 046 findings

These findings supersede earlier status notes for the same behavior. See the
[verification record](report.md#session-046) and [remaining acceptance checks](checklist.md).
Earlier observations are retained below for traceability.

| Issue | Result | Remaining risk |
| --- | --- | --- |
| GTKWave macOS live reload SIGSEGV | Mitigated in 3f13b82. No live reload requests. Native trace refreshes, a warning explains external staleness and close/reopen was tested. | The external GTKWave 3.4.0 crash is unresolved. Detached processes, unrelated windows and other builds need independent checks. |
| Keyboard opens the palette or search with Open Folder focused | Fixed in 6439501. Retested automatic input focus, arrow selection, Escape, source match and folder disclosure. | Physical layouts, input methods and accessibility combinations remain open. |
| Light syntax ink was faint | Changed in 6439501. Both normal appearances pass the 4.5:1 token contrast regression. | Other controls, high contrast and full VoiceOver checks remain open. |
| Runtime errors with zero exit | 6439501 detects common failure prefixes and preserves prior waveforms on failure. | Arbitrary output text and nonstandard assertion formats cannot be interpreted reliably. |
| Local sample histories and simulator products in app resources | Fixed in 6439501. Removed folder copy from Xcode resources and reject stale sample directories when packaging. | Recheck before adding new resources. |
| Incidental text reached the foreground shell during a test | Temporary pane test now filters local non-Command typing in its own test window. Both terminal suites passed again. | Full foreground tests still need a logged-in desktop with stable focus. |

### Native CI timeout

The Intel run reached Debug but timed out inside the test host. See
[Session 047](report.md#session-047) for the bounded launch and isolated
fixture changes. Retest Intel separately from the default Apple Silicon job.

## Historical register

Baseline: [840a338](https://github.com/padamatageethasrinivasu137/VerilogIDE/commit/840a338cae41295f5c32a383ada9d07668f87cbe). Updated 2026-12-13. P00 fixes implemented; runtime verification pending. P0 = potential data loss, core usability or release blocker; P1 = required correctness/quality. OPEN = needs work; VERIFY = suspected or runtime-dependent; FIXED requires a commit and regression evidence, not only a code change. Paths are relative to repository root.

| ID | Priority | State | Evidence / symptom | Acceptance or linked task |
|---|---|---|---|---|
| BASE-101 | P0 | VERIFY | Scripts/verify_samples.sh uses src/mux/mux_2.v; committed sample is src/mux/mux2.v. | BASE-04 |
| BASE-102 | P1 | VERIFY | .gitignore lacks former secret/key and local backup exclusions; avoid committing owner backups and sample history. | BASE-03 |
| BASE-103 | P0 | VERIFY | Latest native Xcode build and actual Icarus regression runs not evidenced in this session; earlier source audit cannot establish build success. | BASE-05/06 |
| BASE-104 | P1 | OPEN | INTEGRATION_NOTES.md may describe removed duplicate editor/backups despite duplicated editor files remaining; reconcile with actual source, not claims. | ED-01, REL-03 |
| SCOPE-101 | P1 | VERIFY | FPGA commands, panels, settings, palette and workflow remain in AppState, app menus and workspace views. | SCOPE-01/02 |
| DOC-101 | P0 | OPEN | AppState.swift closeProject forcibly closes project tabs. Unsaved buffers can be discarded. | DOC-02 |
| DOC-102 | P0 | OPEN | AppState.swift close Save action calls save then finish even on error; saveAll has no success contract. | DOC-01, SIM-04 |
| DOC-103 | P0 | OPEN | Dirty buffer vs external disk edit has no reliable conflict-resolution save gate. | DOC-03 |
| DOC-104 | P0 | VERIFY | Deferred live editor text propagation and tab view destruction can race Save/Run/tab switch. | DOC-05 |
| DOC-105 | P0 | VERIFY | Dirty window/app quit and missing-file recovery require actual lifecycle verification. | DOC-02/04 |
| FS-101 | P0 | VERIFY | Local watcher/rename/deletion improvements exist; verify symlinks, containment, duplicate/nested roots, collision and dirty descendants rather than assuming safe. | FS-02/03/04 |
| FS-102 | P1 | VERIFY | File tree deep nesting, external watcher coverage, selection/expansion stability, multi-root targeting and large/binary files require tests. | FS-05/06/08 |
| FS-103 | P1 | VERIFY | Existing file selection/terminal cwd interaction and clipboard/import operations need behavioral review. | FS-02/07 |
| ED-101 | P0 | OPEN | WorkspaceViews.swift uses PlainTextEditor; CodeEditor.swift is a second implementation; duplicate EditorFindReplace.swift files. | ED-01/02 |
| ED-102 | P0 | OPEN | WorkspaceViews.swift diagnostic jump searches literal backslash-n instead of actual newline; search jumps need unified routing. | ED-08 |
| ED-103 | P1 | OPEN | Active EditorPane is recreated via .id(t.id); per-tab native undo, selection and scroll state not guaranteed. | ED-05 |
| ED-104 | P1 | VERIFY | Line numbers, syntax rendering, highlight performance, wrap/scroll and keyboard focus must work in the actual editor; previous rendering defect needs regression. | ED-02/03/04/09/10 |
| TERM-101 | P0 | OPEN | TerminalView.swift advertises xterm-256color but TerminalScreen handles only limited escape codes; source explicitly excludes full-screen TUI. | TERM-01/03/08 |
| TERM-102 | P1 | OPEN | Terminal renderer replaces all attributed text each update; Unicode cell width and scrollback performance need full emulator. | TERM-04/06 |
| TERM-103 | P0 | VERIFY | PTY partial writes, exit/reap, resize and repeated terminate paths need lifecycle verification. | TERM-02/04/05 |
| SIM-101 | P0 | OPEN | AppState+Run.swift invokes saveAll without propagating failure to simulation preparation. | SIM-04 |
| SIM-102 | P0 | OPEN | SimulationManager.execute resets stopRequested; cancellation before execute can be lost; ProcessRunner launch/termination race needs regression. | SIM-05 |
| SIM-103 | P1 | VERIFY | Project switching, log/history routing, stale VCD display and result identity need run-specific isolation; local version improves previous-waveform behavior. | SIM-08, WAVE-03 |
| SIM-104 | P1 | OPEN | Regex dependency resolver cannot represent all HDL packages/includes/constructs; compiler flags whitespace splitting and path quoting need explicit configuration. | SIM-02/03 |
| SIM-105 | P0 | VERIFY | Existing VCD deletion before execute and run directory pruning must prove ownership and containment; local path validation is not proof of ownership. | SIM-07, CLEAN-01/03/04 |
| WAVE-101 | P1 | VERIFY | VCD parser limits and GTKWave launch/zoom/error paths need fixture and tool verification; native timing renderer out of scope for v1. | WAVE-01/02/03 |
| CLEAN-101 | P0 | OPEN | Simulation cleaner can delete files by extension and entire generated directory; cannot distinguish user VCD/GTKW from IDE output. | CLEAN-01/03/04 |
| CLEAN-102 | P1 | OPEN | Toolbar cleanProjectArtifacts and FPGA cleanBuild/rebuild are different workflows. Owned .gtkwaverc/config and stale waveform refresh need coverage. | CLEAN-02/05 |
| UI-101 | P1 | OPEN | Current source layout not yet accepted against owner's supplied dark reference; no actual runtime screenshot comparison. | UI-01..06 |
| REL-101 | P0 | VERIFY | No current proof of complete end-to-end native interaction and installation; unit tests alone insufficient. | REL-01..06 |

## Resolution protocol

For each defect: reproduce (or document a source-level invariant), link task ID, write regression, implement bounded fix, record exact tests and commit, then mark FIXED only after required verification. If a risk is disproved, mark NOT REPRODUCED with evidence. Keep resolved rows/history; add new IDs for newly discovered problems. Never conceal failed tests or close a blocker merely because work moved to a later phase.

## Current blockers

Native AppKit UI testing and macOS Xcode builds require a Mac or macOS runner; actual GUI acceptance needs owner/local testing. Icarus and GTKWave availability must be established on the test host. No current evidence that those runtime tests have passed on baseline 840a338. Earlier review was static (and previous archive-check results are not a substitute for current build evidence). These are verification constraints, not reasons to rewrite existing functionality.

## P00 implementation note

Sample path corrected and sample execution isolated in temporary copies; ignore protections restored. FPGA toolbar/menu/palette routes, visible FPGA panels and automatic FPGA settings/report loading are excluded; legacy sources remain. Simulation tool discovery limited to Icarus, vvp, GTKWave and Homebrew. Cleanup is blocked when busy and rejects a build path resolving to the root; ownership safety remains open (do not use Clean on important projects yet). Scope and sample runtime gates remain pending macOS verification.

P00 verification addendum: all six Swift changes at 85acf50 passed syntax parsing and both shell scripts passed syntax checks with matching blob hashes. Mock tool sample isolation passed 6/6; real simulator/native build and history-filter regression remain pending. macOS CI workflow published at 60085aa. No full phase acceptance yet.

## Owner-reported P00 simulation blocker

| ID | Priority | State | Evidence / symptom | Acceptance |
|---|---|---|---|---|
| SIM-106 | P0 | VERIFY | Owner reports testbench not detected and simulation cannot run. Source-level defects: direct-open source root misses sibling tests; exact conventional folder names only; immediate DUT matching rejects indirect instances and standalone testbenches; missing-waveform continuation lost exact selection. Hotfix added bounded project discovery, transitive matching, explicit chooser, standalone support and continuation context. Focused Linux Swift harness passed; exact owner project and native runtime remain unverified. | SIM-02, P00 Mac acceptance |

| WAVE-102 | P0 | VERIFY | Owner reports VCD generated but no GTKWave window; launch discarded diagnostics, used undocumented -rcfile spelling and reported success on failed process. Corrected documented flags, startup diagnostics and overlapping launch handling. Owner Mac screenshot confirms actual GTKWave launch, four ordered signals and full 0–165 ns range; automated failure-path regression remains pending. | WAVE-02, P00 gate |

SIM-106 owner evidence: mux2 testbench detection, compile, execution and VCD generation passed on Mac; broader cases remain pending.

## P00 verification follow-up

- WAVE-102: reported visible-window failure resolved in the owner's mux2 workflow after a189bdc. Do not close broader WAVE-02 gate until regression and remaining cases pass.
- BASE-105 (P0, VERIFY): macOS CI run 49076055356 at a189bdc executed 14 tests; 12 passed, two test cases failed (three assertions). Project root discovery and fake GTKWave launcher assertions appear affected by macOS path aliases. Corrected physical-path containment, bounded workspace stop and mock launcher comparisons by file identity rather than path spelling; added a symlink fixture and assertion diagnostics. New CI result pending; no complete P00 acceptance.

- WAVE-103 (P1, VERIFY): owner reports running mux2.v and mux2_tb.v opens separate GTKWave windows despite targeting the same waveform.vcd. Added canonical VCD keyed viewer registry, per-path launch reservation and periodic Tcl reload/raise with private request and acknowledgment. Unacknowledged handoffs are conservatively retained; manual reload or IDE restart may be required for unsupported builds. Actual GTKWave compatibility, close/reopen and reload behavior remain unverified.

- WAVE-104 (P1, VERIFY): owner confirms existing viewer retained but not focused; Tcl reload not acknowledged. Native AppKit cooperative activation now attempted independently before reload using live tracked viewer PID, fresh Tcl heartbeat PID or unique exact full-VCD window title (when accessible). Tcl presentation moved before reload, and reload error captured separately. No unrelated process activated by filename-only guessing; no new viewer opened by activation. Actual foreground behavior and optional Tcl reload remain owner Mac checks.

- WAVE-105 (P1, VERIFY): owner confirms foreground activation works, but startup opens first few ps rather than full 165 ns. GTKWave upstream issue https://github.com/gtkwave/gtkwave/issues/526 and fix 8c2107b describe skipped initial fit on early layout. Added explicit calculated base-2 save-file zoom fallback, retained initial fit, and best-effort Tcl fit after acknowledged reload. Fallback assumes 900 logical waveform pixels; exact fit depends on actual pane size and GTKWave version. Owner runtime retest pending. WAVE-104 focus symptom resolved; automatic reload still not acknowledged.

P01 checkpoint: DOC-101/102/103 and DOC-104 addressed in source (save result, close confirmation, byte baseline conflict, synchronous editor edits); verify Mac UI, quit/last-window behavior and race edges before closure. FS guards, text/header creation and copy import added; clipboard, case-only rename, lazy tree and complete filesystem service remain open. Save compare/write is not a cross-process transaction; concurrent external write in the narrow interval is still possible.

P02 checkpoint: consolidated the actually working AppKit wrapper into CodeEditor.swift, retained the syntax tokenizer and ruler, removed old unused editor and duplicate uncompiled find UI, fixed search/diagnostic line routing with UTF-16/CRLF line map, kept one native editor/undo manager per open tab, added status, wrap setting and keyword completion. UI rendering, undo routing, large-file performance, bracket matching and broader editor acceptance remain open; retained tab views trade memory for preservation.

P03 checkpoint: SwiftTerm v1.10.1 selected (Swift tools 5.9; MIT; immutable revision). Native emulator replaces the partial screen model, persistent per-session AppKit view replaces repeated transcript rebuild. Host-owned PTY uses serialized DispatchIO and process monitor, bounded pending input and guarded close escalation. Dependency build, native terminal interaction, launch/exit/close and stress tests remain required. No clipboard control by untrusted escape sequences. Do not mark TERM gates passed until verified.


- ED-105 (P0, OPEN): owner screenshot at cd6b3af shows 1–10 in the ruler and Ln 9 Col 10 status, but no source glyphs. Recurrence of earlier ruler-associated blank editor. Possible causes: legacy TextKit fallback, geometry/clip changes, draw-time layout, attributes, or mounted editor compositing. No confirmed root cause. Added isolated interactive Diagnostics > Editor Rendering Lab with E01–E08, staged geometry/engine logging and visibility observations. Production editor deliberately unchanged. Use scratch experiments and collect report; if all pass, isolate production find rendering and tab compositing next.

- FS-104 (P0, VERIFY): Owner LLDB backtrace captured on src click identifies AppState.selection.setter (frame 16), Combine publication (frames 9–15), SwiftUI Binding setter (frames 28–29), OutlineListCoordinator.outlineViewSelectionDidChange (frames 30–37) and NSOutlineView tap (frame 46). Direct List(selection: $app.selection) is the confirmed publication path for this warning. Replaced direct binding with deferred latest-request handoff guarded by selection revision and existing workspace membership; ignore stale open callbacks. Native retest pending. Does not establish ED-105 root cause; leave ruler, highlighting and document edits unchanged.

ED-105 evidence update: E01 and E04 visible, E02 partially visible with overlapping 48-point ruler, E03/E05 blank, E06 visible, E07/E08 blank. Explicit TextKit 1 does not cure the custom-ruler defect; engine transition is not required, and highlighting is not necessary for failure. Exact paint/layout interaction not yet proven. Added scratch-only E09/E10 with independent clipped NSView gutter and explicit TextKit 1; production unchanged. Owner visual validation pending.

ED-105 (VERIFY): owner E09/E10 screenshots establish visible text and line numbers together, including newly inserted lines in E09 and syntax-colored initial text in E10. Replaced production NSRulerView attachment with the same independent clipped sibling gutter and explicit TextKit 1. Legacy failing ruler retained solely for lab reproduction. Exact legacy paint mechanism still unconfirmed; production regression retest pending. Lab applies colors once, so newly typed E10 keywords need not recolor there; production retains its existing scheduled highlighting.

- TERM-105 (P1, VERIFY): owner Xcode reports PTYSession conformance to TerminalViewDelegate crosses main actor isolation (Swift 6 error). Pinned SwiftTerm protocol has unisolated requirements. Made all witnesses nonisolated; input, resize and bell bridge to the main actor, synchronous for normal main-thread callbacks and queued for unexpected background callbacks; no TerminalView crosses the bridge. Kept session main-actor isolated and clipboard/link policies unchanged. Standalone Swift 6.2.1 strict-concurrency probe passed; actual native warning removal and interactive behavior pending.

- UI-106 (P1, VERIFY): owner screenshot confirms production gutter/source colors and successful simulation, but bottom panel has an empty band, tab-dependent heights and bottom status appears to obscure final log row. Source uses VSplitView with only min/ideal bottom height and safeAreaInset status. Replaced with explicit shared bounded panel geometry, separate status row, uniform headers and constrained tab content. Actual clipping mechanism not independently confirmed; native visual retest pending. ED-105 production visibility is confirmed by screenshot; broader editor checks remain pending.

- FS-105 (P0, VERIFY): owner runtime issue breakpoint screenshot shows AppState.sheet.setter -> promptRename(_:) at line 579 -> SidebarView keyboard closure -> SwiftUI keyboard event dispatch. Confirmed direct Return handler publishes during view update. Command-Delete has an analogous direct alert publication (preventively addressed; not independently reproduced). Deferred keyboard dialog requests, captured selection revision/request, revalidated selected path/workspace containment and absence of another modal. Existing confirmation and filesystem operations unchanged. Native retest pending. System AppIntents/GlassEffectWindow/ViewBridge warnings not established as causes.

- FS-106 (P1, VERIFY): owner screenshots show mux3.v tab and successful move status while explorer still shows mux2.v; reopening shows mux3.v. Filesystem move and tab remap already occur and refreshTrees reloads disk; path-only node equality and recursive DisclosureGroup caching are plausible presentation causes, not a measured internal SwiftUI trace. Replaced with immutable structural snapshots and a flat visible-row projection, explicit expansion state and stable path row IDs. Avoid unchanged watcher publication and unrelated tab remaps. Native sidebar regression pending.

FS-106 owner retest confirms immediate rename display; macOS CI run 49141790132 at 4c08321 succeeded. Other FS-11 cases remain open. FS-02 transfer core adds no-overwrite copy/move and guarded case-only rename; full race/symlink audit remains open.

FS-02/03: Native clipboard and batch selection checkpoint adds session-local Cut, Finder copy interoperability and one batch deletion confirmation with identity and dirty-buffer revalidation. Native focus/keyboard and destructive acceptance remain open. Finder Option-Paste external moves, multi-item drag gestures and asynchronous large-file transfers not implemented; external paste always copies. Existing explorer refresh and editor text remain separate.

FS-06: implemented lazy explorer loading, persisted show-hidden option and child symlink non-traversal. Removed eight-level truncation from the visible explorer path (defensive 256-level limit). Root and open-document parent watchers retained; actual macOS watcher and UI stress tests pending. Large individual directory enumeration and full external-write detection remain limitations.

- UI-107 (VERIFY): owner screenshots show toolbar controls relocate when native NavigationSplitView toggles. Replaced split with independent content-only width animation and fixed window toolbar toggle; native visual acceptance pending.
- FS-107 (VERIFY): owner reports Return works but other explorer shortcuts do not. Source confirms CodeEditor automatically makes itself first responder on opening/activation and sidebar key handlers rely on SwiftUI focus, with possible menu precedence conflicts. Replaced with local AppKit key monitor scoped to dedicated explorer hosting subtree and explicit editor focus intent. Exact native event-delivery failure not independently traced; owner retest required.

UI-107/FS-107: owner reports working perfectly at 92b9a27; broad focus/modal/resize and acceptance matrix remain open. DOC-06 (VERIFY): new document recovery checkpoints persist dirty text outside workspace; explicit restore retains original baseline and flags missing or changed files. No automatic source writes. Periodic coalescing can lose the latest fraction of a second in a sudden crash, and very large buffers may not be recoverable. Native testing pending.

- FS-108 (VERIFY): owner Xcode warns NSEvent Sendable conformance unavailable in WorkspaceViews.swift. Local monitor returned NSEvent? from MainActor.assumeIsolated, whose generic result requires Sendable. Return Bool instead; original event or nil returned by outer callback. Apple documents local monitor callbacks on main thread. No unchecked conformance, suppression, async event dispatch or change to route semantics. Focused Swift 6 probe passed; native retest pending.

- ED-106 (P0, VERIFY): owner Xcode screenshot after simulating and_gate_tb.v without its design shows EditorTab.cursorLine.setter (frame 16), EditorPane onCursor (17), CodeEditor.Coordinator.publishCursor (18), selection callback (19), CodeEditor.updateNSView (27). Source confirms synchronous cursor publication from programmatic setSelectedRange, including diagnostic jump and reload. Defer/coalesce cursor status only, read latest selection/line map, reject inactive or detached editor; explicitly schedule after reload/jump. Compiler Unknown module type is expected, not a simulation engine bug. Native retest pending.

ED-106 owner confirms expected compiler error displays after fix; macOS CI run 49233947317 succeeded. ED-14 implementation adds bracket matching/pairing for HDL only; not a full parser, disables above 262144 UTF-16 units, native undo/input acceptance pending.

ED-14 owner confirms working; macOS CI at bb8d627 succeeded. A separate TPC issue queue os_log fault paused the debugger; continuing restored operation. No complete backtrace obtained, not attributed to editor or system with certainty. ED-15/16: lexical editor indentation/line commands and bounded module lookup implemented; native undo/focus/performance and semantic scope resolution remain open. Automatic block completion inserts missing closers at EOF or immediately before a distinct enclosing closer with only whitespace intervening; ambiguous or populated bodies are not guessed. Project lookup scans a bounded subset and may omit modules in large projects; multiple known declarations are not silently chosen.

ED-16 now additionally suggests declared ports in simple and parameterized module named connections; this is lexical recognition, not elaboration or scoped SystemVerilog language-server support. Duplicate known declarations disable contextual selection.

ED-17 (VERIFY): old find engine selected first match on every text edit and retained stale ranges after replacement until another view update; fixed with current-text rebuild, explicit selection-relative navigation and immediate replacement refresh. Closed/inactive search requests are discarded; bounded results refuse partial Replace All. Project search rejects stale query/root results. Native verification and complete project search indexing remain pending.

- ED-108 (P0, VERIFY): owner reports call to main actor-isolated initializer init() in synchronous nonisolated context. CI 49280821703 job 151622884195 confirms CodeEditor.swift:435:26, Coordinator.findEngine stored-property initializer constructs @MainActor EditorFindReplaceEngine. Added explicit nonisolated init() to engine; default fields are Sendable value data, no UI accesses. All engine methods and mutable state remain actor isolated. No unsafe Sendable conformance or changes to find behavior. Native compiler verification pending.

- ED-108 follow-up (P0, VERIFY): initializer-only fix did not resolve the owner SDK's four subsequent diagnostics at CodeEditor.swift:444,464,466,810. Audited all callers: cancelFindUpdate from NSViewRepresentable.updateNSView; discardCommands/update from the deferred DispatchWorkItem submitted to DispatchQueue.main; render from initial/deferred/native-view highlighting. Removed explicit engine-wide actor annotation and the now-unnecessary nonisolated initializer, restoring the coordinator's existing synchronous ownership convention with dispatchPrecondition(.onQueue(.main)) at every externally callable engine method. No unchecked Sendable, no actor-assumption bridge capturing a non-Sendable coordinator, no deferred text publication. Runtime queue checks replace static isolation at this boundary; native build and UI retest remain required.

- ED-109 (VERIFY): owner screenshots show endmodule remains at body indentation until Return/Space. Typed-closer planning now checks prospective token and uses the existing lexical alignment engine before a single native insertion. Direct keyboard only, no paste/IME/undo rewriting; existing identifier suffix blocks correction. Exact keyword prefixes can transiently align if the user later extends them into a longer identifier (e.g. end_count); full semantic inference is not attempted. UI-109 (VERIFY): owner reports apparent leading spaces at column one due to 12 pt horizontal inset plus fragment padding and 8 pt gutter label inset; changed to 2 + 2 pt and 5 pt respectively; retain independent sibling gutter and vertical geometry.

ED-109/UI-109 owner confirms both fixes working. ED-19 native CI 49567300472 completed successfully. ED-21: avoid duplicate line scans and repeated full match repaint; bound full-document syntax coloring at 262144 UTF-16 units with visible notice. Large-document editing remains supported but syntax colors are deliberately disabled above budget; full incremental lexer and actual macOS performance measurements remain open.

- CLEAN-106 (P0, VERIFY): owner reports extensionless alu8_flags_sim/flag_register_sim, three .ide.gtkwaverc files and simulation/8085 remain after Clean. Old command removed arbitrary .vcd/.gtkw by extension and recursively deleted build/sim, while ignoring other artifacts. Replaced with bounded content-based candidate recognition plus explicit full preview and per-entry revalidation; no arbitrary recursive removal. Custom/unmarked Tcl and save files are preserved. Legacy Icarus signatures do not prove ownership: user must review. Automatic recursive prune disabled until ownership-based retention is implemented. Open documents, busy simulation/waveform launch and changed project/settings protected. External process activity cannot be detected reliably; preview warns. POSIX descriptor-relative no-follow traversal and inode/metadata checks reduce path races but are not an atomic compare-and-unlink transaction against malicious concurrent renames. Native confirmation/partial-result testing pending.

- CLEAN-107 (P0, native regression corrected, session 034). At fb57341 run the reviewed cleanup XCTest on macOS. Three assertions fail because calling skipDescendants on preserved leaves can skip subsequent nested entries. Prune directories only. The unchanged test now passes, including the replaced-parent symlink check. Real VVP and VCD positive and lookalike negative cases pass. Historical signatures still require review.
- BASE-106 (local checkout). The pre-existing deletion of Samples/mux2_demo/src/mux/andgate.v causes the second sample to fail. Leave the deletion intact and verify all six cases from a temporary git archive of the committed Samples and verification script.

- TERM-106 (P1, corrected in session 035). SwiftTerm raw buffer export emitted a NUL after a wide glyph and lost a combined accent. The native selection decoder preserves both. The dependency search service is a stub, so Find uses a read-only NSTextView snapshot. Reopen for live updates. History position is preserved by row within the retained buffer. Eviction can change that row’s text and SwiftTerm clears selections during new output.
- TERM-107 (P0, verification in progress). Immediate app termination could bypass close escalation and waitpid. Wait for retiring as well as open shells before replying to AppKit. Native harness exercised running and HUP-resistant shells, duplicate close and a single shutdown completion. Full app quit with dirty documents and independently detached jobs remains a separate check. No process group or unrelated PID is signalled.
- TERM-108 (P1, verification in progress). Fixed horizontal stacks prevented resizing. Group-wide fallback could clear unrelated panes, tab switching lost the selected pane and nested manager changes could leave menus stale. Native splits, observed commands, responder-based routing and deferred focus updates implemented. Physical shortcut, drag and sheet checks pending.
- BASE-107. [CI 49601848985](https://github.com/padamatageethasrinivasu137/VerilogIDE/actions/runs/49601848985) for 29a2f4b ended in failure. Job 152747016985 was cancelled before any step ran. GitHub annotations report hosted macOS arm64 capacity and failure to acquire a runner after 15 minutes. No code failure established by this run.

### Session 036 — 2026-12-15

- SIM-105 (P0, mitigated). Previously, if simulation/wave.vcd was a nonempty directory, removal before vvp could delete its entire contents. The new test puts important.v inside this directory in a temporary project. The IDE now stages output separately, validates it and publishes an alternate on collision. A regular file edited after the first run also survives. A narrow race between final identity check and replacement still exists with a concurrent external writer. Run only trusted HDL. Inputs relative to the old output folder need adjusted paths.
- SIM-101/102. The native coordinator blocked Run after an external dirty-file conflict. Previously execute could forget Stop and a cancelled handle could still run. Tests now cover cancellation before execution, while running, bounded output and a subsequent run. Indexing itself can still delay Stop. Long logs may omit later assertion markers.
- SIM-103/104. A prior result now carries a Previous label. Quoted settings and ordered source overrides passed compilation. Automatic dependency inference is still heuristic. Multi-project UI routing and full language coverage remain open.
- WAVE-101/103/104/105. Time-zero files were rejected because zero doubled as the missing timestamp sentinel. A real time-zero dump now passes. Viewer configuration moved into private control storage to prevent overwriting custom files. Automatic reload lacked acknowledgement on this Mac. Test foreground separately from PID reuse, zoom and displayed contents.
- WAVE-104. A first reuse reported active. Two subsequent checks after a fresh run failed despite a successful activation request. Use cooperative activation with the IDE as source and check the frontmost PID during the request. A probe that relied on incidental focus could not always establish its initial key window. The controlled test hides only its verified child, gives its own window focus and then requests reuse. Failed-save comparison now takes its baseline after the intentional rerun.
- BASE-107 repeated on [P03 run 49605544809](https://github.com/padamatageethasrinivasu137/VerilogIDE/actions/runs/49605544809). Job 152760331637 was cancelled before steps after 15m02s. GitHub reported hosted Mac capacity and no runner acquired.

### Session 037 — 2026-12-15

- CLEAN-01/03/04. Header recognition alone also matches a user's copy of an Icarus waveform. Verified Clean now checks private local records, ignores supplied project manifests and rejects changed or multiply linked files. Build → Review Legacy Simulation Files retains the old content review for explicitly selected legacy cleanup. Never confirm that list if personal simulation output is included.
- Closing a modal confirmation can overlap a different IDE instance's run. The same project directory now carries a nonblocking advisory lock for a run, preview or removal. A lost lock causes preservation. An external process that ignores advisory locks can still race the final system call. Stop outside tools first.
- Receipts expire after 128 recorded runs per project. Reset preferences, relocated projects, inaccessible directories and malformed catalogs can leave additional files for manual review. Partial testbench output and private viewer controls are outside automatic retention. This setting bounds eligible compiler builds, not total disk use.

### Session 038 — 2026-12-22

- ED-110 (P1, VERIFY) — macOS smart quotes change HDL strings and numeric literals on entry. Plain-text mode alone left substitutions enabled. ED-22 configures each production source view when created. Verify typing, undo and reopening on the owner's keyboard. Existing curly punctuation is preserved. The native production editor probe passed on Intel macOS at ee36f0d. Manual checks on the owner Mac remain open.
- BASE-107 — the previous job for d48223c had no assigned runner and ran no steps. The new workflow separates Linux Icarus checks and offers both Intel and Apple Silicon macOS runners. See session 038 results in [report.md](report.md).

### Session 039 — 2026-12-25

- UI-101 / UI-01 (VERIFY). Five file buttons crowded the toolbar. Stop could report stopping while idle through Build. Clean appeared available during viewer launch even though its handler rejected the request. Session 039 aligns command availability and retains the file actions in File. Check the window chrome, shortcut routing and state transitions on macOS.

### Session 040 — 2026-12-25

- UI-101 / UI-02 (VERIFY). The fixed default gave 260 of 1280 points and the upper bound omitted the divider. The layout now accounts for the handle before allocating Explorer space. Check the new heading, native selection color, long names, double-click reset and resizing with an expanded project on macOS.

### Session 041 — 2026-12-25

- REL-05 (VERIFY) — No identified source-level licensing blocker for owner-authorized MIT. The SwiftTerm notice matches upstream at its pinned revision. See [third-party notices](THIRD_PARTY_NOTICES.md). Candidate binary contents, resolved packages, external redistribution rights if packaging changes, signing and notarization still require verification before release.

### Session 042 — 2026-12-25

- DOCS-07 (VERIFY) — Earlier workspace image predates the current Explorer/toolbar
  layout. Guides label it as historical; no invented screenshot or current native
  acceptance. Repeat the fresh-user install simulator/GTKWave walkthrough and
  capture real current panels after UI acceptance.
- DOCS-06 (OPEN) — Existing Icarus fixtures verify compilation/run and expected
  output structure, not exhaustive output assertions. New progressive exercises
  require self-checking HDL and CI evidence before being advertised as verified.

### Session 043 — UI-03 and UI-04

- UI-101 (VERIFY). The editor used system colors in dark mode and activating a distant tab could leave its label outside the visible strip. Check the adaptive palette, tab visibility, long filenames and appearance changes on the owner Mac.
- UI-106 (VERIFY). A fixed 280-point default gave inconsistent proportions on taller windows. Preserve positive saved heights and test double-click reset, extreme drags, panel switches and final output visibility. The owner screenshots show UI-02 with different Explorer widths and the terminal open and closed.

### Session 044 — UI-05 and UI-06

- VERIFY. The owner's screenshots showed the status row stopping at the Explorer and a persistent startup recovery message. Verify the shared row, recovery cancellation, skipped records and error feedback. Recovery data must remain available until handled.
- VERIFY. Same-name recent folders now show parent paths. Check long paths at minimum width.
- VERIFY. The ALU waveform was visible despite an inconclusive activation request. Keep process launch, focus and visible traces separate. Six prepared signals do not establish six displayed traces.

### Session 045 — CLEAN-06 (VERIFY)

The owner saw an empty build/sim and three timestamped VCDs after Clean. The log identifies the latest as a collision output. The local receipt and file metadata are unavailable, so the precise exclusion remains unknown. Normal Clean requires verified identity and content. Legacy review previously asked for all eligible files together, including potentially personal dumps. Individual unchecked choices now precede final confirmation. Test with GTKWave closed.
