FROM mcr.microsoft.com/devcontainers/base:ubuntu-24.04

# Icarus Verilog (sim), Verilator (lint), GTKWave (waves), make
RUN apt-get update \
 && apt-get install -y --no-install-recommends iverilog verilator gtkwave make \
 && rm -rf /var/lib/apt/lists/*
