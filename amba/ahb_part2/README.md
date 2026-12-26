# AMBA AHB Part 2: bursts, the ERROR response and the bus

Part 1 ([`amba/ahb`](../ahb/)) wrote an AHB-Lite slave for single transfers.
Part 2 sends **bursts** to the same slave, adds the **two-cycle ERROR response**, and builds the bus around the slaves: decoder, registered mux and default slave.

> **Names:** this code says **master / slave**. Newer Arm documents (AMBA 5) say *manager / subordinate*. Both mean the same thing.

## Run

```bash
make sim     # compile + run testbench
make waves   # GTKWave with signals already arranged
make lint    # Verilator lint
```

From the repo root: `make sim TOPIC=amba/ahb_part2`.

## Files

| File | What it does |
|---|---|
| `rtl/ahb_slave.sv` | The slave from Part 1, **not one line changed** |
| `rtl/ahb_burst_addr.sv` | Next address of a burst, for every INCR and WRAP type |
| `rtl/ahb_default_slave.sv` | Answers addresses that nobody owns, with a two-cycle ERROR |
| `rtl/ahb_bus.sv` | Decoder, saved select (`mux_sel`) and response mux |
| `tb/tb_ahb_part2.sv` | Pipelined master that sends bursts and checks every beat |

## Memory map

| Address | Owner |
|---|---|
| `0x000` – `0x3FF` | slave 1 |
| `0x400` – `0x7FF` | slave 2 (on the bus, not used by the 4 tests) |
| everything else | default slave: ERROR |

Each slave has 64 bytes, which repeat inside its 1 KB region.

## Where does a burst wrap?

1. Block size = beats × size. WRAP4 with words: 4 × 4 = 16 bytes.
2. Cut the memory into blocks of that size: `0x00–0x0F`, `0x10–0x1F`, ...
3. The start address picks the block. The burst stays inside it.

Start at `0x18`: the block is `0x10–0x1F`, so the order is **18, 1C, 10, 14**.

## Tests (1 clock = 10 ns)

| # | Test | Look for in GTKWave | Time |
|---|---|---|---|
| 1 | INCR4 write, then INCR4 read at `0x10` | NONSEQ, then SEQ; one beat per clock | 75–165 ns |
| 2 | WRAP4 read from `0x18` | `HADDR` 18 → 1C → 10 → 14 | 185–235 ns |
| 3 | INCR4 write with one BUSY, then read back | `HADDR` 0x08 twice: BUSY, then SEQ | 255–355 ns |
| 4 | INCR4 write to `0x800` (nobody there) | `HRESP` high for 2 cycles, `HTRANS` goes to IDLE | 375–425 ns |

The testbench also checks the next-address logic for every burst type and size.

## Interview questions

Try them yourself first, then click to see the answer.

<details>
<summary><b>Q1.</b> WRAP4, word size, start at 0x38. Which four addresses?</summary>

**38, 3C, 30, 34.** The block is 4 × 4 = 16 bytes, so `0x38` is in the block `0x30–0x3F`. After `0x3C` the address goes back to `0x30`.
</details>

<details>
<summary><b>Q2.</b> Why does the ERROR response take two cycles?</summary>

Because of pipelining. When the ERROR appears, the master already has the **next** address on the bus. The first cycle (`HREADY = 0`, `HRESP = 1`) gives it time to change HTRANS to IDLE and cancel that transfer. The second cycle (`HREADY = 1`, `HRESP = 1`) ends the failed one.
Cancelling is allowed, not required: the master may also continue the burst.
</details>

<details>
<summary><b>Q3.</b> What is the difference between BUSY and HREADY = 0?</summary>

**BUSY** comes from the master: "I need a break inside my burst". **HREADY = 0** comes from the slave: "I need more time for this data". Neither of them ends the burst.
</details>

<details>
<summary><b>Q4.</b> Why must an incrementing burst not cross a 1 KB boundary?</summary>

The smallest address space for one slave is 1 KB, and slaves start on 1 KB boundaries. A burst that stays inside 1 KB can never run from one slave into another. The master must stop and start a new burst with NONSEQ at the boundary.
</details>

<details>
<summary><b>Q5.</b> Why is the mux select registered?</summary>

HSEL belongs to the address on the bus **now**. The data comes one phase later, when HSEL may already point to another slave. So the select is saved when `HREADY = 1`, and the saved copy drives the mux.
</details>

<details>
<summary><b>Q6.</b> What does the default slave do?</summary>

It answers when no other slave owns the address. A NONSEQ or SEQ transfer gets the two-cycle ERROR. IDLE and BUSY get a zero-wait OKAY. Without it, an access to a hole in the memory map gets no proper answer.
</details>
