# Try VerilogIDE with a small circuit

Start with the [first simulation walkthrough](quick-start.md) using a spare
copy of the source/testbench files (not the version-controlled fixtures). Record the commit with
`git rev-parse --short HEAD` before you start.

1. Open the module and testbench in separate tabs. Find the assignment to
   `y`. Predict its value for `a = 2'b10` with `sel = 0` and `sel = 1`.
2. In the testbench, type the following lines **after** the existing repeat
   loop and **before** `#10 $finish;`. Type the punctuation directly to
   exercise your keyboard layout.

   ```verilog
   a = 2'b10;
   sel = 1'b0;
   #1 $display("sel=0 y=%b", y);
   sel = 1'b1;
   #1 $display("sel=1 y=%b", y);
   ```

3. Save and reopen the testbench. Confirm the quotes stayed straight. Run
   the simulation and compare the displayed values with your prediction.
   The expected values are 0 followed by 1.
4. Check the last transitions in the waveform. If a viewer still shows the
   previous run, check **Signals → Trace**. Close the old GTKWave window and open the new VCD.

If anything was confusing, [share feedback](https://github.com/padamatageethasrinivasu137/VerilogIDE/issues/new/choose).
Include your environment, the first step that differed, what you expected
and what you saw. Share a cropped screenshot only if it contains no private data.
