# Preparing the first release

The current branch is a development build. This document is a checklist for
the maintainer. The [acceptance ledger](../checklist.md) records actual results.

## Candidate checks

- Record the candidate commit, macOS version, architecture, Xcode and Icarus
  versions. Use a fresh checkout at that revision. Verify that the test
  results correspond to the same source and scripts.
- Run `CAPTURE_SAMPLE=1 Scripts/test_all.sh`, `Scripts/verify_terminal.sh`,
  `VERIFY_GTKWAVE=1 Scripts/verify_terminal.sh` with a logged-in desktop and
  GTKWave, and `Scripts/build_app.sh`. Inspect warnings and failures.
- Confirm the app resources contain no sample histories, generated binaries or waveforms. Recheck the local signature and compare both license files.
- Review `build/sample-workspace.png` for legibility, accurate sample content
  and privacy. Check the actual toolbar, keyboard focus, tabs, resizing and
  accessibility on a Mac. Repeat [the student exercise](TRY_IT.md).
- On a disposable account, start with no prior settings, then update an
  existing installation with sample files. Test missing tools, denied access,
  save conflicts, unsaved quit, crash recovery and relaunch. Confirm that
  unexpected files survive Clean. Preserve backups and the previous build.
- Walk through the [beginner documentation](index.md) from a fresh disposable
  checkout on the candidate Mac build; verify install/update, tool discovery,
  first simulation, file/recovery workflows and waveform reading. Refresh
  actual screenshots and label the candidate revision; ensure tutorial and
  shortcut claims match the app. Keep the DOCS gate open until reviewed.
- Review the [defect register](../problems.md) and resolve remaining release
  blockers or record explicit owner decisions. Original code is MIT-licensed;
  review [third-party notices](../THIRD_PARTY_NOTICES.md), inspect resolved dependencies
  and the candidate's embedded libraries, and compare its bundled LICENSE and
  LICENSE-SwiftTerm.txt to their source files. Review distribution signing and
  notarization before distributing an app. Re-audit any newly bundled tools/assets.
- Obtain maintainer approval of the revision and screenshots before tagging.
  Publish release notes, supported platforms, known limitations, update
  instructions and checksums for any distributed artifacts.

## Recovery

If a build fails, open the previous known-good checkout separately. Keep the
current checkout and unsaved changes intact. Look under **File Operations →
Recover Unsaved Documents** before editing a restored project. Check recovered
content against disk and save a separate copy before resolving any conflict.
