# AMBA AHB Part 1: writing an AHB-Lite slave

An AHB-Lite slave (a 64-byte memory) with wait states and byte/halfword writes, plus a **pipelined** testbench master that checks every transfer.

Part 1 covers single transfers, the address/data phase pipeline, wait states and HSIZE.
[Part 2](../ahb_part2/) adds bursts (HBURST, SEQ, WRAP), the two-cycle ERROR response, and the bus around many slaves.

> **Names:** this code says **master / slave**. Newer Arm documents (AMBA 5) say *manager / subordinate*. Both mean the same thing.

## Run

```bash
make sim     # compile + run testbench
make waves   # GTKWave with signals already arranged
make lint    # Verilator lint
```

From the repo root: `make sim TOPIC=amba/ahb`.

## Memory map

| Offset | Region | Wait states |
|---|---|---|
| `0x00` – `0x1F` | FAST | 0 |
| `0x20` – `0x3F` | SLOW | 2 (`HREADYOUT` low for 2 cycles) |

Every transfer gets an OKAY response (`HRESP = 0`) in Part 1.

## The bus in the testbench

The testbench puts **two** copies of the slave on a small bus, so the waves show how a real AHB-Lite system routes signals:

| Part | What it does | In GTKWave |
|---|---|---|
| Decoder | `HSEL_s1` for 0x000–0x03F, `HSEL_s2` for 0x100–0x13F (address phase) | group *Decoder* |
| Mux select | `mux_sel`: the HSEL saved at each edge where `HREADY = 1`, so it points at the slave in the **data** phase | group *Mux* |
| Mux | passes that slave's `HREADYOUT`, `HRDATA`, `HRESP` on as `HREADY`, `HRDATA`, `HRESP` | groups *Slaves into the mux* and *Mux* |
| HREADY | goes to the master **and into both slaves** | group *Mux* |

The saved view also shows the inside of both slaves (`addr_phase_valid`, the `dph_*` flops, `wait_cnt`, `wr_en`, `rd_en`) and some memory words of slave 1.

## The one idea to remember

The address phase of the next transfer overlaps the data phase of this one.
So in the data phase, `HADDR` already shows the **next** address, and the slave must work from a **saved** copy:

```systemverilog
// save the address phase, only when the bus is ready
if (HREADY) begin
    dph_valid <= HSEL & (HTRANS == NONSEQ || HTRANS == SEQ);
    dph_addr  <= HADDR;
    ...
end
```

## Tests (1 clock = 10 ns)

| # | Test | Look for in GTKWave | Time |
|---|---|---|---|
| 1 | Single write `0x00 = DEADBEEF` | address 35–45 ns, `HWDATA` one cycle later | 35–55 ns |
| 2 | Single read `0x00` | `HRDATA = DEADBEEF` in the data phase | 75–95 ns |
| 3 | Write 0x04, write 0x08, read 0x04, read 0x08 back-to-back | one transfer per clock; `HADDR` is always one step ahead of `HWDATA`/`HRDATA` | 115–165 ns |
| 4 | Write + read the SLOW half (`0x20`) | `HREADY` low twice for 2 cycles each, `wait_cnt` 0→1→2; the read address is **held** while the write waits | 185–255 ns |
| 5 | Byte write at `0x05`, halfword write at `0x0A` | `dph_lanes = 0010` then `1100`; reads give `1111AA11` and `BEEF2222` | 275–325 ns |
| 6 | Slow write on slave 1, then write + read on slave 2 | 355–375 ns: `HSEL_s2 = 1` but `HREADY = 0`, so `dut2.addr_phase_valid` stays 0. `mux_sel` goes 01 → 10 → 01 | 345–435 ns |

## Interview questions

Try them yourself first, then click to see the answer.

<details>
<summary><b>Q1.</b> What are the two phases of an AHB transfer, and how do they overlap?</summary>

The **address phase** (HADDR, HTRANS, HWRITE, HSIZE) and the **data phase** (HWDATA or HRDATA, HREADY, HRESP).
The address phase of transfer N+1 happens in the same cycle as the data phase of transfer N. That pipelining is how AHB reaches one transfer per clock.
</details>

<details>
<summary><b>Q2.</b> Why must the slave register HADDR and HWRITE?</summary>

In the data phase, HADDR and HWRITE already belong to the **next** transfer. If the slave used the live HADDR to write or read, it would use the wrong address. Try it: change the read to use `HADDR` instead of `dph_addr` and test 3 fails.
</details>

<details>
<summary><b>Q3.</b> What is the difference between HREADY and HREADYOUT?</summary>

`HREADYOUT` is what **one slave** drives: "I am ready / I need a wait". `HREADY` is the **bus** signal: the mux picks the HREADYOUT of the slave in its data phase and sends it to the master **and to every slave**.
A slave accepts a new address phase only when `HREADY = 1`, because another slave may still be stretching its data phase.
</details>

<details>
<summary><b>Q4.</b> What does the master do during a wait state?</summary>

It holds the address phase of the next transfer **and** the HWDATA of the current write stable until HREADY goes high. See test 4: the read address to `0x20` stays on the bus during the write's wait states.
</details>

<details>
<summary><b>Q5.</b> AHB-Lite has no write strobes. How does a byte write work?</summary>

`HSIZE` gives the size (byte, halfword, word) and the low bits of `HADDR` give the position. The slave works out the byte lanes from them. The master puts the data on the matching lane: a byte write to `0x05` uses `HWDATA[15:8]`.
</details>

<details>
<summary><b>Q6.</b> What must a slave do when HTRANS is IDLE?</summary>

Nothing: no read, no write. But if it is selected, it must still answer with a **zero-wait OKAY** (`HREADYOUT = 1`, `HRESP = 0`) in the following cycle.
</details>
