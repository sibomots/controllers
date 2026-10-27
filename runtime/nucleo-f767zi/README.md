<!--
// ============================================================================
// This file is part of this repository
//
// Copyright (c) 2026 Jeff Wandling
// All Rights Reserved.
//
// Licensed under BSD 3-Clause
// Redistribution and use in source and binary forms, with or without
// modification, are permitted under the terms of the BSD 3-Clause license.
// See the LICENSE file for the full text.
// ============================================================================
-->

# NUCLEO-F767ZI runtime

The GNAT runtimes this repo uses for NUCLEO-F767ZI,
`light-tasking-stm32f769disco` and `light-stm32f769disco`, are written
for the STM32F769I-DISCOVERY board. Their clock setup assumes that
board's 25 MHz crystal. NUCLEO-F767ZI feeds HSE from the ST-LINK's
8 MHz MCO output (UM1974). Built unmodified, `Setup_Pll` programs
PLLM = 25 and the chip runs at 64 MHz instead of 200 MHz.

`build-rts.sh` builds a project's own copy of the runtime with three
edits to two of its sources:

| Source | Edit |
|---|---|
| `s-bbbopa.ads` | `HSE_Clock_Frequency` 25 MHz -> 8 MHz |
| `setup_pll.adb` | `HSE_Bypass` False -> True |
| `setup_pll.adb` | `HSEBYP` written before `HSEON` (RM0410: `HSEBYP` is writable only while HSE is off) |

## Resulting clock tree

From RM0410, `RCC_PLLCFGR` and `RCC_CFGR`:

| | Value |
|---|---|
| PLL input (HSE / M) | 8 MHz / 8 = 1 MHz |
| VCO (x N) | 400 MHz |
| SYSCLK = HCLK (/ P = 2) | 200 MHz |
| PCLK1 (APB1, / 4) | 50 MHz |
| PCLK2 (APB2, / 2) | 100 MHz |

Read back on hardware: `RCC_PLLCFGR` = `0x27406408` (M = 8, N = 400,
P = /2, source HSE), `RCC_CFGR` = `0x3800940a` (SWS = PLL, HPRE = /1,
PPRE1 = /4, PPRE2 = /2). USART3 at BRR = 434 runs at 115200 baud.

## How a project uses it

The project's build script runs

    ../../runtime/nucleo-f767zi/build-rts.sh light-tasking-stm32f769disco rts

before `gprbuild`, and the project's `.gpr` names the result:

    for Runtime ("Ada") use Project'Project_Dir & "rts/light-tasking-stm32f769disco";

`build-rts.sh` finds the installed runtime next to `arm-eabi-gcc` on
`PATH` and copies its sources into `rts/` on the first run. It makes
the edits above on the installed GNAT's own stock files and writes the
results into the copy's `gnat_user/`, which the runtime's project file
searches before `gnat/`. Each edit must match exactly once, or the
script stops. It then rebuilds `libgnat.a` (and `libgnarl.a` for the
tasking runtime) with the runtime's own `runtime_build.gpr` /
`ravenscar_build.gpr`. Later runs only recompile what changed. `rts/`
is a build product: it is gitignored and removed by the project's
`--clean-only`.

The installed toolchain is not modified. The edited sources must be
compiled into the runtime library itself: the linker takes `Setup_Pll`
from `libgnat.a`, so a separately compiled `setup_pll.o` is never used.

## Checking an image

    arm-eabi-objdump -d bin/<image>.elf | grep -E 'movs\s+r[0-9]+, #25\b'

finds the stock PLLM if it is present. The map file shows which
`libgnat.a` supplied `setup_pll.o`; it should be the one under the
project's `rts/`.

## Toolchain versions

Because the edits are made on whatever stock sources the installed GNAT
has, no copy goes stale on an upgrade. Tested with GNAT 15.3 (Linux)
and 16.1 (Windows), whose runtimes differ elsewhere in `setup_pll.adb`.
If a later release changes one of the three edited lines, the script
stops and names the line.

<hr>
Copyright 2026 Jeff Wandling<br>
