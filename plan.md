# VerilogIDE — v1.0.0 master completion plan

**Established:** 2026-12-13  
**Source baseline:** [840a338](https://github.com/padamatageethasrinivasu137/VerilogIDE/commit/840a338cae41295f5c32a383ada9d07668f87cbe) (owner's integrated Mac source).  
**Status:** P06 UI-05 status and UI-06 visual verification in progress. Review native workspace captures and owner interaction checks before UI acceptance. CLEAN-06 follow-up adds individual legacy selection and keeps receipt checks intact. P03–P05 have native Mac regression coverage. Earlier acceptance gates remain open. Automatic retention requires opt-in and matching build receipts. Legacy cleanup always requires individual path review.
**Authority:** Owner's scope and approved dark workspace reference supplied 2026-12-13. This document governs development; [checklist.md](checklist.md) is the acceptance ledger, [problems.md](problems.md) the defect register, and [report.md](report.md) the session log.

## 1. Product and non-goals

Deliver a stable, complete native macOS IDE for Verilog and SystemVerilog source editing, project and filesystem operations, a genuinely interactive integrated terminal, local RTL simulation with Icarus Verilog, waveform inspection and safe generated-artifact cleanup. Optimize for everyday RTL learning and design, not an FPGA suite. Preserve existing working features and the owner's recent changes. Keep SwiftUI/AppKit and the local VerilogIDECore Swift package; no Electron, browser editor or whole-app rewrite.

FPGA synthesis, implementation, bitstreams, pin planning, hardware detection/programming, Vivado/remote FPGA and FPGA reports are **out of scope**. Remove their commands, panels, menus, settings, shortcuts and automatic discovery from the active v1 workflow. Existing FPGA sources may be isolated and retained for future use; do not delete user FPGA project files or silently migrate existing data. Keep shared process, diagnostics and project utilities where needed by simulation. No AI features, ASIC synthesis or unrelated expansion. Native waveform rendering is a later enhancement, not a v1 gate: reliable VCD signal inspection and GTKWave integration are required.

## 2. UI contract — owner-approved visual reference

Reproduce the supplied dark workspace mockup as the target, not merely a loose inspiration. Maintain native macOS controls, typography, accessibility and backing-scale rendering; the mockup is a design illustration, not a screenshot or functioning simulation.

```
╭──────────────────────────────────────────────────────────────╮
│ ● ● ●  VerilogIDE           ▶ Run    ■ Stop   Waveform Clean │
├───────────────────┬──────────────────────────────────────────┤
│ EXPLORER          │ alu.v ×       alu_tb.v                   │
│ ⌄ ALU_Project     ├──────────────────────────────────────────┤
│   ⌄ src           │ 1  module alu (                         │
│       alu.v       │ 2      input [7:0] a, b,                 │
│       adder.v     │ 3      input sel,                        │
│   ⌄ testbench     │ …      …                                 │
│       alu_tb.v    │ 9  endmodule                             │
│   › simulation    ├──────────────────────────────────────────┤
│   README.md       │ Terminal    Problems   Simulation Signals│
│                   ├──────────────────────────────────────────┤
│                   │ alu_project % …                          │
│                   │ PASS: All test cases completed           │
│                   │ alu_project % ▌                          │
├───────────────────┴──────────────────────────────────────────┤
│ ● Ready                              Ln 7, Col 1 UTF-8 Verilog│
╰──────────────────────────────────────────────────────────────╯
```

### Visual requirements (UI-01 through UI-06)

- Native traffic lights at upper left; title VerilogIDE; one compact unified toolbar with prominent green Run, muted Stop when idle, Waveform and Clean in that order. Secondary operations via native menus, contextual actions and shortcuts rather than crowding this toolbar.
- Full-height left explorer, approximately 26% of the content width in the reference at the reference aspect ratio, with an uppercase EXPLORER heading, hierarchical disclosure controls, indented filenames and rounded muted-blue selection. Resizable sidebar; preserve expanded folders. Explorer continues beside the bottom panel. Automatic width follows 26% within the existing 210–420 point bounds. Dragging saves a fixed width. Double-clicking restores automatic sizing.
- Right-side editor fills the upper workspace. Compact horizontal file tabs: active tab has a blue top accent, close control, dark editor background; inactive tab muted. Dirty-state indicator and file path tooltip. Monospaced code, muted line-number gutter, lavender keywords, mint accents, subtle gray text; real selection and insertion cursor.
- Lower panel is confined to the right side and initially about 35–38% of the right workspace excluding tabs. Resizable and toggleable. Automatic height targets 36% after reserving the divider and tab strip. A drag saves a point height and double-click restores automatic sizing. Visible tab order exactly Terminal, Problems, Simulation, Signals; active tab has blue underline. Other useful functions (e.g. search, history, output) may be accessible via menus or contextual views without adding permanent tabs to this strip.
- Terminal near-black background, mint prompt/command accents where emitted by the real shell, neutral output, native selection, stable caret and scrollback. Do not fake prompts, command output or PASS messages.
- Full-width bottom status bar: green Ready indicator when idle, honest busy/error states; right aligned live Ln/Col, encoding and language. Avoid ornamental controls and redundant dividers.

Approximate reference palette (sRGB design targets, not measured exact pixel values): toolbar/status #282D33, sidebar #1E252D, tab strip #222932, editor #171B23, terminal #14191E, active selection #344E62, accent #72B0F8, text #C7CED8, muted #8894A3, syntax lavender #D29BE6, mint #94DDBB, Run green #285A43. Use adaptive semantic tokens and sufficient contrast; dark is the reference target, support light/system appearance without losing layout. No caption or outer black border from the illustrative image inside the app. Native controls and accessibility may necessitate small spacing differences; record and review deviations rather than changing the visual direction. Validate at 1280×820 and minimum supported window size (960×600 unless changed with owner approval), Retina, resize and fullscreen. Capture real screenshots for final owner comparison.

## 3. Architecture and invariants

- SwiftUI workspace shell + AppKit-native editor/terminal components. Separate workspace/document store, filesystem service, editor session state, terminal manager/emulator, simulation coordinator, run/artifact store and settings. Use focused native menus and first-responder routing.
- One authoritative editor and one find/replace engine compiled by Xcode; remove redundant paths only after feature parity. Per-document identity and state must survive tab switches, rename and move.
- All application-owned filesystem mutations use a validated service with component-aware paths, collision handling, explicit external import semantics, canonical root checks and symlink-safe destructive operations. Real shell remains an explicitly user-controlled shell, not a sandboxed file manager.
- Never silently discard dirty buffers or overwrite external edits. Save success must be observable; failed save aborts close/run. Confirm explicit discard; handle app quit and window/project close. Atomic writes with supported encoding/newline preservation, recovery path for missing files and conflicts.
- Simulation operates on an immutable run context (project root, top, sources, arguments, settings, run ID). No UI project switch may redirect results. One controlled run at a time; cancellation is effective from preparation through completion. Compiler/runtime success is distinct from assertions and waveform availability.
- Generated artifacts have recorded ownership and bounded retention. Never infer ownership from filename extension alone; never delete user sources, existing unowned VCD/GTKW, arbitrary a.out, symlink targets or data outside the owned root. Cleanup previews scope, is blocked while busy and reports failures.
- Prefer existing native terminal emulation library (evaluate SwiftTerm, license, pinned revision, compatibility, accessibility and footprint) over extending the current incomplete parser. Do not declare full xterm capabilities until demonstrated. Keep PTY I/O, process lifecycle and UI rendering separate. No unnecessary dependencies.

## 4. Execution phases (strict dependency order)

| Phase | Work | Exit gate |
|---|---|---|
| P00 | Baseline, repo hygiene, tests/CI and FPGA scope isolation | Clean source/build baseline or explicit environment blocker; reference UI contract and all intended simulation entry points inventoried |
| P01 | Filesystem, explorer and document safety | FS and DOC acceptance tests pass, no silent loss, live tree synchronization |
| P02 | Unified production editor | ED acceptance tests pass including actual native rendering, navigation and tab state |
| P03 | Native terminal | TERM acceptance tests pass including interactive TUI, PTY lifecycle and real macOS input |
| P04 | Simulation and waveform integration | SIM and WAVE tests pass using actual Icarus; valid, invalid, multi-TB, timeout and cancellation cases |
| P05 | Safe artifact cleanup | CLEAN tests pass with adversarial path/ownership fixtures and busy-state checks |
| P06 | UI integration and polish | UI-01..06 and workflow integration tested; real screenshots compared with owner reference |
| P07 | Release verification and packaging | All required gates pass on macOS, owner accepts reference/workflows, clean reproducible release; tag v1.0.0 only after approval |

P00: Start with latest main; fix sample filename and ignore regression, isolate test runs in temp folders, establish reproducible Xcode build and core/sample tests, add macOS CI where permitted. Inventory source references and menu commands; hide FPGA-only functionality without breaking shared code. Document minimum supported OS, toolchain and build/install steps.

P01: Make safe file and folder creation (including arbitrary text files), open, Save/Save All/Save As, rename, duplicate, copy/cut/paste, drag/drop/import, move to Trash, explicitly confirmed permanent delete if retained, reveal and Open Terminal Here. Handle selection vs active workspace, nested roots, multi-select, path collisions/case-only rename, permissions, hidden/binary/large files and external changes. Reuse and harden existing watchers; lazy tree, preserve expansion/selection, coalesce events. Test dirty close, quit, save failure and external conflicts first.

P02: Consolidate live PlainTextEditor/CodeEditor and duplicate find engine. Preserve existing shortcuts. Implement native line numbers, highlighting, bracket matching, indentation, comment and line operations, keyword/module completion, find/replace, go-to-line, diagnostic/search jumps, correct Unicode/CRLF line mapping, text selection/clipboard/undo, per-tab selection/scroll/undo, wrapping settings and live status. Ensure editing is synchronous at save/run boundary, avoid stale deferred updates; profile large files.

P03: Keep pinned SwiftTerm, one persistent native view per session and one split direction per tab. Use a read-only snapshot for terminal search and await owned child reaping on quit. Use real configured login shell and cwd, nonblocking ordered writes, UTF-8/wide/combining characters, ANSI 16/256/truecolor, alternate screen, cursor/scroll regions, bracketed paste, resize/SIGWINCH, interrupt, child reaping and robust exit. Support native mouse/keyboard, selection, clipboard, find, scrollback, clear and focus. File selection must not steal terminal focus or spawn terminals. Test zsh, Python, vim/nano/top (where installed), shell pipelines, high-volume output and split isolation.

P04: Retain Icarus compiler/runtime, testbench detector and dependency index as helpers. Add project-scoped settings, explicit sources/order/top overrides, include paths/defines and properly tokenized compiler flags. Abort on save errors, capture run-specific output/diagnostics, make Stop and timeout deterministic and distinguish process error from testbench assertion outcomes. Isolate per-run outputs, preserve testbench text, handle dumpfile/dumpvars/wrapper and missing/invalid VCD. Show current vs previous result distinctly; signal inspection, ordering, GTKWave launch and missing-tool guidance; no auto-install without consent.

Session 036 decision — key local preferences by canonical project path. Run vvp in a fresh sibling of the configured output directory. Reuse a stable viewer URL only when the last published file still matches its receipt. Retain extra output for review and never recursively remove the requested dump path.

P05: One cleanup service and command for toolbar/menu/palette. Use manifest/owned directories, canonical containment, no symlink traversal, preserve unknown files, active-run locking, accurate preview/count/result, bounded prune of owned run IDs only. Synchronize explorer, waveform state and history. Never clear user history or files merely because of extension.

Session 037 decision — persist up to 128 run manifests per canonical project in local user preferences. Project-supplied files cannot authorize removal. Default Clean requires verified outputs. Separate legacy review remains available. Opt-in retention after success keeps ten recorded builds, removes only eligible compiler products and empty run folders, and leaves waveforms and history alone.

P06: Apply exact visual contract with native layout; simplify menus/toolbar, bottom tabs, settings, command palette and status. Verify keyboard routing between editor, terminal, sidebar and sheets, responsive resizable panels, accessibility/VoiceOver and color contrast. Restore workspace preferences and recent projects; end-to-end edit/run/stop/waveform/clean flow. No feature regressions.

P07: Run unit/integration and macOS UI acceptance on pinned commit, test clean install/update without losing existing files/settings, verify tool absence, real sample projects and release build. Owner reviews actual screenshots and behavior before merge/release tag.

## 5. Working protocol for every session

- Read all four governance documents and current branch HEAD; inspect changes since baseline. Start the first unchecked unblocked task in order. Owner override (2026-12-13): commit bounded implementation checkpoints directly to `main` for pull-and-test on the Mac; no separate development branch is required. Never force push or overwrite owner work. Do not begin implementation during planning-only session.
- Make bounded coherent commits, preserve existing features, add regression tests before/with each fix, and review diff. Do not use generated samples, backups, credentials, machine-specific paths, waveform outputs or local history as commits.
- Run appropriate tests and actual macOS checks where possible. Record commands, environment, exact results, commit and limitations. Syntax parsing is not a build; CI is not human UI acceptance. Unavailable tests remain unchecked/blocked, not passed. Independent unblocked tasks can proceed after documenting environment blockers; do not mark a phase accepted with unmet gates.
- Update checklist, problems and report each session, publish progress with source changes. Do not rewrite acceptance criteria to make failed tests pass. Scope changes or release approval require owner agreement. Escalate destructive changes and major architecture deviations; otherwise proceed through authorized tasks without unnecessary re-planning.
- Final session summary: phase/task IDs, commit, files changed, actual tests, blockers and next task. Stop at the owner's requested boundary, a genuine blocker, or completed release criteria. No claim of autonomous background execution.

## 2026-12-22 editor and release preparation

ED-22 addresses literal quote entry in the native source editor. Keep automatic
substitutions off there without changing system defaults, existing files or
terminal behavior. Exercise the actual AppKit view and a saved HDL example.
BASE-107 needs independent sample checks and an alternate macOS runner.
Prepare onboarding, feedback and release documents alongside the existing
acceptance gates. On 2026-12-25 the owner authorized MIT for original project
code and free official distribution. See [LICENSE](LICENSE) and
[third-party audit](THIRD_PARTY_NOTICES.md). Binary distribution review and
all release acceptance gates remain open.

## Documentation phase (DOCS, parallel preparation for P07)

2026-12-25 owner authorized a comprehensive beginner and developer documentation
set. This work does not supersede P06 implementation or native acceptance.
Use [docs/index.md](docs/index.md) as the reader entry point and the following
bounded tasks:

- DOCS-01: Audit actual implementation, current dependency/build scope and prior evidence. Keep development-stage limitations explicit.
- DOCS-02: Installation, tools, update/recovery and first simulation, with a disposable sample copy.
- DOCS-03: Workspace, project/files, editor, terminal, preferences and focus-aware keyboard reference.
- DOCS-04: Simulation, VCD/GTKWave, troubleshooting, FAQ and beginner circuits using known fixtures.
- DOCS-05: Developer architecture, reproducible commands, contributor/release guidance and documentation link checks.
- DOCS-06: Expand progressive tutorials (half/full adder, counter, FSM and ALU) with self-checking testbenches and CI evidence.
- DOCS-07: Repeat all beginner steps on a clean candidate Mac, verify minimum supported platform/toolchain and physical shortcuts, and obtain actual current screenshots of workspace, settings, toolchain, simulation, Signals and external waveform. Mark older images as historical; remove private data.
- DOCS-08: Obtain a new-user review and maintain guide/fixture evidence with each UI or workflow change. Consider a searchable documentation site after the content and release candidate are accepted; no publishing authorization assumed.

DOCS-GATE: All guides source-reviewed, links and example checks pass, native
walkthrough and current screenshots approved, known limitations documented
and maintainer/user review recorded before stable release. Do not mark
manual tasks accepted from CI alone.

## 6. Release criteria

Every required checkbox in checklist.md is verified, all P0/P1 issues resolved or explicitly owner-approved non-blocking deferrals, no known data-loss defect, actual macOS Xcode build and native interactions verified, actual Icarus sample and regression simulations pass, reference workspace accepted by owner, and installation/recovery documentation complete. Tagging and merging release require owner approval. No FPGA feature work in v1.


### Session 046 — Cleanup scopes and HDL indentation

- P05: expose Clean Build, Clean Waveforms, Clean All Generated Files and Advanced Cleanup in Build, toolbar and palette; keep receipt-backed modes disjoint and retention unchanged. Show sizes and require explicit confirmation; revalidate under the existing lease. Advanced uses opt-in content recognition in simulation/build and direct external output folders, not recursive bundle removal. Keep source/scripts/GTKWave settings/recovery data and unknown files.
- P02: extend lexical indentation for for/foreach headers, control-line begin, always @*, declaration blocks (property/sequence, covergroup, checker, primitive/table, specify, clocking, config) and avoid common declaration-lookalikes. Preserve the existing four-space policy, document terminators and native input pipeline.
- Gate: 53 existing tests plus new fixtures; native Debug/Release, manual owner Mac tests and recovery acceptance pending. No AppIcon, Xcode project or license changes; no release.
