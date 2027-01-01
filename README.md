# VLSIZEN RTL

Code from the **VLSIZEN** YouTube channel: RTL, testbenches and waveforms for every episode.
Clone it, run it, break it, learn from it.

## Topics

### AMBA protocols ([`amba/`](amba/))

#### APB ([`amba/apb/`](amba/apb/))
An APB slave with wait states, PSTRB and PSLVERR, plus a self-checking testbench.
Includes the register map, the test list with GTKWave time windows, and interview questions with answers.

#### AHB ([`amba/ahb/`](amba/ahb/))
An AHB-Lite slave (small memory) with wait states and byte/halfword writes, plus a pipelined testbench master.
Part 1: address/data phase pipelining, HREADY, HSIZE.

#### AHB Part 2 ([`amba/ahb_part2/`](amba/ahb_part2/))
Bursts (INCR, WRAP, BUSY), the two-cycle ERROR response, and the bus: decoder, registered mux and default slave.

#### AHB-to-APB bridge ([`amba/ahb_apb_bridge/`](amba/ahb_apb_bridge/))
A slave on AHB and the master on APB: wait states, PSTRB, bursts and the two-cycle ERROR. Reuses the blocks from the episodes above.

#### AXI
Coming soon.

## Tools

- **Icarus Verilog**: simulation
- **GTKWave**: waveforms
- **Verilator**: lint
- **make**

## Three ways to run

### 1. GitHub Codespaces (nothing to install)

Click **Code → Codespaces → Create codespace**. The tools are already installed.
Run `make sim` in the terminal (from the repo root, or inside `amba/apb/`).
To see waves, use either:
- **In VS Code:** open the `.vcd` file. The VaporView extension shows it.
- **GTKWave:** open the **Ports** tab, then open port **6080** in the browser (password `vscode`). Run `make waves` in the terminal; GTKWave opens on that desktop.

### 2. Dev container on your PC (Docker)

Needs Docker (Docker Desktop on Windows/Mac) and VS Code with the **Dev Containers** extension.
Open this folder in VS Code, then choose **Reopen in Container**.
Everything else is the same as Codespaces. GTKWave runs at http://localhost:6080 (password `vscode`).

### 3. Install the tools yourself

Ubuntu / Debian / WSL:

```bash
sudo apt install iverilog gtkwave verilator make
```

macOS (Homebrew):

```bash
brew install icarus-verilog verilator make
brew install --cask gtkwave
```

Then, from the repo root (or inside a topic folder such as `amba/apb/`), run:

```bash
make sim     # compile + run, prints PASS/FAIL
make waves   # open GTKWave
make lint    # Verilator lint
```
