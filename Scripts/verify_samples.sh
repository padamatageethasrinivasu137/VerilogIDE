#!/bin/bash
# Verify the bundled simulation samples using the same Icarus flow as the IDE.
# Usage: Scripts/verify_samples.sh (requires iverilog + vvp on PATH)
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SOURCE_SAMPLES="$ROOT/Samples"
B="$(mktemp -d "${TMPDIR:-/tmp}/verilogide-samples.XXXXXX")" || exit 2
SAMPLES="$B/Samples"
pass=0
fail=0
trap 'rm -rf "$B"' EXIT
ok()  { echo "  PASS  $1"; pass=$((pass + 1)); }
bad() { echo "  FAIL  $1"; fail=$((fail + 1)); }

if ! command -v iverilog >/dev/null 2>&1 || ! command -v vvp >/dev/null 2>&1; then
  echo "ERROR: Icarus Verilog (iverilog + vvp) is required. Install with: brew install icarus-verilog" >&2
  exit 2
fi

# Copy source fixtures only, never generated files or existing waveform output.
# Each simulator invocation writes exclusively to this temporary workspace.
for project in mux2_demo no_testbench invalid_verilog multiple_testbenches missing_dumpvars; do
  mkdir -p "$SAMPLES/$project/simulation" || exit 2
  cp -R "$SOURCE_SAMPLES/$project/src" "$SAMPLES/$project/" || exit 2
  if [ -d "$SOURCE_SAMPLES/$project/testbench" ]; then
    cp -R "$SOURCE_SAMPLES/$project/testbench" "$SAMPLES/$project/" || exit 2
  fi
done

printf '1. mux2_demo: compile + run + VCD\n'
if (
  cd "$SAMPLES/mux2_demo" &&
  rm -f simulation/waveform.vcd &&
  iverilog -g2012 -s mux2_tb -o "$B/mux2.vvp" src/mux/mux2.v testbench/mux2_tb.v &&
  (cd simulation && vvp -n "$B/mux2.vvp" >/dev/null) &&
  [ -s simulation/waveform.vcd ] &&
  grep -q '\$enddefinitions' simulation/waveform.vcd
); then ok "mux2 VCD generated and valid"; else bad "mux2_demo"; fi

printf '2. and_gate: compile + run + VCD\n'
if (
  cd "$SAMPLES/mux2_demo" &&
  rm -f simulation/and_gate.vcd &&
  iverilog -g2012 -s and_gate_tb -o "$B/and_gate.vvp" src/mux/andgate.v testbench/and_gate_tb.v &&
  (cd simulation && vvp -n "$B/and_gate.vvp" >/dev/null) &&
  [ -s simulation/and_gate.vcd ] &&
  grep -q '\$enddefinitions' simulation/and_gate.vcd
); then ok "and_gate VCD generated and valid"; else bad "and_gate"; fi

printf '3. no_testbench: project has no testbench module\n'
if grep -hE '^[[:space:]]*module[[:space:]]+[A-Za-z_][A-Za-z0-9_$]*_tb([[:space:]]|;|\()' "$SAMPLES/no_testbench"/src/*.v >/dev/null 2>&1; then
  bad "unexpected testbench module"
else
  ok "no testbench module present"
fi

printf '4. invalid_verilog: compilation must fail with a source location\n'
if (cd "$SAMPLES/invalid_verilog" && iverilog -g2012 -s mux2_tb -o "$B/invalid.vvp" src/mux2.v testbench/mux2_tb.v 2>"$B/invalid.err"); then
  bad "invalid Verilog unexpectedly compiled"
else
  rc=$?
  if grep -qE '^src/mux2\.v:[0-9]+:' "$B/invalid.err"; then
    ok "compiler rejected input with source line (exit $rc)"
  else
    bad "compiler failed without expected src/mux2.v line diagnostic"
  fi
fi

printf '5. multiple_testbenches: both candidates exist\n'
n=$(grep -hE '^[[:space:]]*module[[:space:]]+[A-Za-z_][A-Za-z0-9_$]*_tb([[:space:]]|;|\()' "$SAMPLES/multiple_testbenches"/testbench/*.v | wc -l | tr -d ' ')
if [ "$n" = "2" ]; then ok "found two testbench modules"; else bad "expected 2 testbenches, found $n"; fi

printf '6. missing_dumpvars: wrapper emits VCD without editing the testbench\n'
if (
  cd "$SAMPLES/missing_dumpvars" &&
  cat > "$B/wrapper.v" <<WRAPPER
module __ide_wave_dump; initial begin \$dumpfile("$B/wrapper.vcd"); \$dumpvars(0, mux2_tb); end endmodule
WRAPPER
  iverilog -g2012 -s mux2_tb -s __ide_wave_dump -o "$B/wrapper.vvp" "$B/wrapper.v" src/mux2.v testbench/mux2_tb.v &&
  (cd "$B" && vvp -n "$B/wrapper.vvp" >/dev/null) &&
  [ -s "$B/wrapper.vcd" ] &&
  ! grep -q '\$dumpvars' testbench/mux2_tb.v
); then ok "generated wrapper works; original testbench unchanged"; else bad "missing_dumpvars"; fi

# Exercise private copies in paths with spaces.
for example in half_adder full_adder counter sequence_fsm alu; do
  work="$B/RTL exercises/$example"
  mkdir -p "$work" || exit 2
  cp -R "$SOURCE_SAMPLES/Exercises/$example/src" "$SOURCE_SAMPLES/Exercises/$example/testbench" "$work/" || exit 2
  if (
    cd "$work" &&
    iverilog -g2012 -Wall -s "$example"_tb -o check.vvp src/*.sv testbench/*.sv &&
    vvp -n check.vvp > result.txt &&
    grep -qx "PASS $example" result.txt &&
    ! grep -Eq '^(ERROR|FATAL|FAIL):' result.txt &&
    grep -q '\$enddefinitions' "$example.vcd"
  ); then ok "$example self-check and waveform"; else bad "$example"; fi
done

echo
echo "passed=$pass failed=$fail"
[ "$fail" -eq 0 ]
