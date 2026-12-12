# AMBA APB: writing an APB slave

An APB4-style slave with a small register bank, plus a testbench that acts as the APB master and checks every transfer.

> **Names:** this code says **master / slave**. Newer Arm documents say *manager / subordinate* (AMBA 5) or *requester / completer* (APB spec). They all mean the same thing.

## Run

```bash
make sim     # compile + run testbench
make waves   # GTKWave with signals already arranged
make lint    # Verilator lint
```

## Register map

| Address | Name | Access | Note |
|---|---|---|---|
| `0x00` | REG0 | RW | |
| `0x04` | REG1 | RW | used for the PSTRB test |
| `0x08` | REG2 | RW | |
| `0x0C` | REG3 | RW | slow register: 2 wait states; read data appears only when `PREADY = 1` |
| `0x10` | ID | RO | `0xA9B0_2026`; writing to it gives PSLVERR |
| other | — | — | PSLVERR |

## The one line to remember

```systemverilog
assign wr_en = PSEL & PENABLE & PWRITE & PREADY & ~PSLVERR;
```

Data is saved only at the clock edge where all of these are true.

## Tests (1 clock = 10 ns)

| # | Test | Look for in GTKWave | Time |
|---|---|---|---|
| 1 | Write REG0 = `DEADBEEF` | `wr_en` pulse, `reg0` changes | 45–65 ns |
| 2 | Read REG0 | `PRDATA = DEADBEEF` while `PREADY = 1` | 75–95 ns |
| 3 | Write REG3 (slow) | `PREADY` low 2 cycles, `wait_cnt` 0→1→2 | 105–145 ns |
| 4 | Read REG3 (slow) | `PRDATA = 0` during the wait, then `12345678` together with `PREADY = 1` | 155–195 ns |
| 5 | `PSTRB = 0001` on REG1 | `FFFFFFFF` → `FFFFFFAA` | 205–285 ns |
| 6 | Read ID | `PRDATA = A9B02026` | 295–315 ns |
| 7 | Write ID | `PSLVERR = 1`, ID unchanged | 325–375 ns |
| 8 | Read address `0x20` | `PSLVERR = 1` | 385–405 ns |

## Interview questions

Try them yourself first, then click to see the answer.

<details>
<summary><b>Q1.</b> What is the minimum number of clock cycles for one APB transfer?</summary>

**2 cycles**: one setup cycle and one access cycle. Each wait state (`PREADY = 0`) adds one more cycle.
</details>

<details>
<summary><b>Q2.</b> Why do we need PENABLE if PSEL is already there?</summary>

`PSEL` says *which* slave is selected. `PENABLE` says *which phase* we are in: 0 = setup, 1 = access.
Without it the slave cannot tell setup from access. With back-to-back transfers to the same slave, `PSEL` stays high, and `PENABLE` going low again is what marks a new transfer.
</details>

<details>
<summary><b>Q3.</b> Who drives PREADY? What happens if it is tied to 1?</summary>

The **slave** drives `PREADY`. If it is tied to 1, the slave never adds wait states and every transfer takes exactly 2 cycles. That is fine for simple register blocks that can always respond in time.
</details>

<details>
<summary><b>Q4.</b> When is PSLVERR valid?</summary>

Only in the **last cycle** of the transfer, when `PSEL`, `PENABLE` and `PREADY` are all 1. At any other time the master ignores it. It is good practice to keep it low outside that cycle, as this RTL does.
</details>

<details>
<summary><b>Q5.</b> Can APB do bursts or pipelining? Why not?</summary>

**No.** APB does one transfer at a time, and each one needs its own setup and access phase. That keeps the interface small and low power, which is all peripherals need. Bursts and pipelining are what AHB and AXI are for.
</details>

<details>
<summary><b>Q6.</b> How does PSTRB write only one byte?</summary>

`PSTRB` has one bit per byte lane. `PSTRB[n] = 1` means `PWDATA[8n+7:8n]` is written; lanes with 0 keep their old value.
Example: `PSTRB = 0001` writes only byte 0. `PSTRB` must be all zeros during a read.
</details>
