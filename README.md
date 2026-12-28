# FIFO Verification

A self-checking, constrained-random SystemVerilog testbench for a 16-deep × 32-bit synchronous FIFO, the buffer from my [burst DMA controller](https://github.com/beshoyibr2719/burst-dma-controller). The goal: prove the RTL works, **and prove the testbench can actually catch bugs.**

## Results

| Check | Result |
|---|---|
| Clean RTL, 50-seed regression | **50 / 50 pass** |
| Injected bug: `count` register one bit too narrow | **Caught on 50 / 50 seeds** |
| Injected bug: `full` asserts at 8 entries instead of 16 | **Caught on every seed** |
| Corner coverage | Full and empty each reached ~5 times per run |

## Architecture

```mermaid
flowchart LR
    G[Generator] --> D[Driver]
    D -->|drives pins| I((fifo_if))
    I --> F[fifo_buffer DUT]
    I -->|watches pins| M[Monitor]
    M --> S[Scoreboard]
```

- **Generator:** randomizes each operation (read or write) and the write data. The write probability alternates between 80% and 20% every 30 operations, so the FIFO is pushed all the way to full and drained to empty. Data is weighted toward corner values (all 0s, all 1s).
- **Driver:** turns each transaction into pin activity through a clocking block. It only drives; it never checks.
- **Monitor:** passive. It only watches the pins and reports accepted writes and reads to the scoreboard.
- **Scoreboard:** a queue that models the FIFO. Writes push, reads pop and compare. Every cycle it also **independently predicts `full` and `empty`** and flags any mismatch.

**Why a separate monitor?** If the driver also reports what happened, a bug in the driver can create an error and hide it at the same time. A passive monitor reports what the DUT actually did, not what the driver thinks happened, so the driver can't grade its own work. It also works unchanged if something else drives the FIFO (like the DMA controller).

## Bugs found along the way

1. **The first bug was in the testbench.** An early run reported 34 errors, every one showing the same value. The scoreboard didn't model that the DUT drops writes when full and ignores reads when empty. I fixed the model, not the DUT.
2. **Count register too narrow (injected).** With a 4-bit `count`, 15 + 1 wraps to 0. The FIFO then reports empty while holding 16 entries, so reads are dropped and writes overwrite the oldest data. Caught on every seed. The compiler also warned about the port width mismatch, which is a reminder never to ignore width warnings.
3. **A blind spot in my own monitor.** The monitor decided which writes were accepted by reading the DUT's own `full` flag. With a bug that asserted `full` at 8 entries, the DUT and the monitor both skipped the same writes and agreed with each other, so nothing failed. The fix: the scoreboard now predicts `full` and `empty` from its own model (16 entries stored = full, 0 = empty) and checks the DUT's flags every cycle. The early-full bug is now caught on every seed. Lesson: never let the DUT grade itself.
4. **Fake failures.** During one regression, a few runs produced no output because the simulator couldn't start, and the loop counted them as failures. A fake fail is as bad as a fake pass, so `run_regression.sh` now reports passed, failed, and didn't-run separately.

## Run it

```bash
vcs -sverilog -full64 -timescale=1ns/1ps rtl/fifo_buffer.sv tb/fifo_tb.sv -o simv
./simv +ntb_random_seed=1      # one run
./run_regression.sh 50         # 50 seeds
```

## Layout

```
rtl/fifo_buffer.sv    DUT
tb/fifo_tb.sv         interface, transaction, generator, driver, monitor, scoreboard, test
run_regression.sh     multi-seed regression
```

## Next

An **asynchronous FIFO** (separate read and write clocks, Gray-code pointers, 2-flop synchronizers), verified with this same testbench.
