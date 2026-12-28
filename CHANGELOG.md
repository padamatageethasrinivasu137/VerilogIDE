# Changelog

## Unreleased · Local 0.9.0 development build

- Added a native VCD trace with a shared cursor, zoom, pan, numeric formats
  and bounded reading. The IDE identifies stale external GTKWave views and
  avoids the macOS reload crash path.
- Kept external viewer warnings with their project during background
  reruns. Rereading a VCD checks whether the tracked viewer is still
  displaying the earlier file.
- Kept project logs, diagnostics, run history and waveforms together when
  switching files. Added project-level compile limits, runtime arguments
  and missing-dump behavior. Runtime assertion messages can fail a run even
  with a successful process exit.
- Added workspace restoration, document recovery and conflict checks,
  Explorer keyboard navigation, exact search selections and editable
  indentation, appearance, terminal and tool preferences.
- Added five SystemVerilog exercises, native controller tests and content
  captures. Local builds check license resources and exclude the sample
  working tree.

See [development notes](docs/RELEASE_NOTES.md), [testing](TESTING.md)
and the [session history](report.md) for details.
