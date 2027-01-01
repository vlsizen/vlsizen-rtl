# AMBA: AHB-to-APB bridge

AHB finishes one transfer per clock. APB needs at least two. The **bridge** connects them: it is a slave on the AHB side and the master on the APB side.

It reuses the blocks from the earlier episodes without changing them: the AHB memory from [Part 1](../ahb/), the AHB bus and default slave from [Part 2](../ahb_part2/), and the register bank from the [APB episode](../apb/).

> **Names:** this code says **master / slave**. Newer Arm documents say *manager / subordinate* (AHB) and *requester / completer* (APB). They mean the same thing.

## Run

```bash
make sim     # compile + run testbench
make waves   # GTKWave with signals already arranged
make lint    # Verilator lint
```

From the repo root: `make sim TOPIC=amba/ahb_apb_bridge`.

## Files

| File | What it does |
|---|---|
| `rtl/ahb_apb_bridge.sv` | **New.** The bridge: saves the address, 4-state machine, two-cycle ERROR |
| `rtl/apb_bus.sv` | **New.** One PSEL per peripheral and the answer mux |
| `rtl/apb_slave.sv` | From the APB episode, used twice |
| `rtl/ahb_bus.sv`, `rtl/ahb_default_slave.sv` | From AHB Part 2 (the bridge takes the place of slave 2) |
| `rtl/ahb_slave.sv` | From AHB Part 1 |
| `tb/tb_ahb_apb_bridge.sv` | Pipelined AHB master, model and protocol checks |

## Memory map

| Address | Owner |
|---|---|
| `0x000` – `0x3FF` | AHB memory |
| `0x400` – `0x4FF` | APB peripheral 1 (`0x40C` is slow, `0x410` is a read-only ID) |
| `0x500` – `0x5FF` | APB peripheral 2 (never slow) |
| `0x600` – `0x7FF` | nobody on APB: error |
| `0x800` and up | AHB default slave: ERROR |

## Tests (1 clock = 10 ns)

| # | Test | Look for in GTKWave | Time |
|---|---|---|---|
| 1 | Write `0x400`, read the ID at `0x410` | address, SETUP, ACCESS; `PADDR` keeps `0x400` while `HADDR` moves on | 35–85 ns |
| 2 | Slow register `0x40C`, write and read | `PREADY = 0` becomes `HREADY = 0` | 105–195 ns |
| 3 | Byte write to `0x401`, read `0x400` back | `PSTRB = 0010`, `PADDR = 0x400` | 215–265 ns |
| 4 | INCR4 write to `0x500` | 4 `PENABLE` pulses, 8 clocks | 285–375 ns |
| 5 | Write to the read-only ID | `PSLVERR` for 1 clock, `HRESP` for 2 clocks | 395–465 ns |

After these, the testbench runs 3000 random steps against a model. They are not in the waves.

## Interview questions

Try them yourself first, then click to see the answer.

<details>
<summary><b>Q1.</b> Is the bridge a master or a slave?</summary>

**Both.** It is a slave on the AHB side and the master on the APB side.
</details>

<details>
<summary><b>Q2.</b> How many clocks does one transfer need, if the peripheral is fast?</summary>

The AHB data phase takes **two clocks** (SETUP and ACCESS), so one wait state. With the address phase it is three clocks.
</details>

<details>
<summary><b>Q3.</b> Why save HADDR, but not HWDATA?</summary>

When SETUP starts, HADDR already shows the **next** transfer, but APB needs the old address until the end. HWDATA arrives exactly in SETUP, and the master holds it while `HREADY = 0`. Real bridges may register the data too, to make timing easier.
</details>

<details>
<summary><b>Q4.</b> The peripheral answers with PSLVERR. What does the AHB master see?</summary>

A **two-cycle ERROR**: first `HRESP = 1, HREADY = 0`, then `HRESP = 1, HREADY = 1`. The first cycle gives the master time to cancel the next transfer.
</details>

<details>
<summary><b>Q5.</b> INCR4 to a fast APB peripheral: how many APB transfers, how many clocks?</summary>

**Four** APB transfers, because APB has no bursts. 4 × 2 = **8** clocks for the data.
</details>

<details>
<summary><b>Q6.</b> The AHB mux needs a saved select, the APB mux does not. Why?</summary>

On AHB, the next address is already on the bus while the current transfer answers. On APB there is one transfer at a time, and PADDR stays the same until it ends.
</details>
