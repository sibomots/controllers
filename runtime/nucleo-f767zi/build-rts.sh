#!/usr/bin/env bash
#  ============================================================================
#  This file is part of this repository
#
#  Copyright (c) 2026 Jeff Wandling
#  All Rights Reserved.
#
#  Licensed under BSD 3-Clause
#  Redistribution and use in source and binary forms, with or without
#  modification, are permitted under the terms of the BSD 3-Clause license.
#  See the LICENSE file for the full text.
#  ============================================================================
#
# Build a NUCLEO-F767ZI copy of a stock GNAT stm32f769disco runtime.
#
#   build-rts.sh BASE_RUNTIME DEST_DIR
#
#   BASE_RUNTIME  light-tasking-stm32f769disco or light-stm32f769disco
#   DEST_DIR      where the built runtime goes, e.g. <project>/rts
#
# Copies the installed runtime's sources into DEST_DIR/BASE_RUNTIME,
# writes this board's versions of two runtime sources into its
# gnat_user/ (which the runtime's project file searches before gnat/),
# and rebuilds libgnat.a (and libgnarl.a for the tasking runtime) with
# the runtime's own project files. The project's .gpr names the result
# in its Runtime attribute. The installed toolchain is never modified.
#
# The board versions are made by editing the installed GNAT's own stock
# files, so they always match that GNAT release:
#
#   s-bbbopa.ads   HSE_Clock_Frequency 25_000_000 -> 8_000_000
#   setup_pll.adb  HSE_Bypass False -> True, and HSEBYP written before
#                  HSEON (RM0410: HSEBYP is writable only while HSE is
#                  off)
#
# Each edit must match exactly once, or the script stops.
#
# Reruns are incremental: the copy is made once, an unchanged board file
# is not rewritten, and gprbuild only recompiles what changed. Delete
# DEST_DIR to start over. See README.md in this directory.

set -e

if [ $# -ne 2 ]; then
    echo "usage: $0 BASE_RUNTIME DEST_DIR" >&2
    exit 1
fi

BASE="$1"
DEST="$2/$BASE"

GCC="$(command -v arm-eabi-gcc || true)"
if [ -z "$GCC" ]; then
    echo "arm-eabi-gcc not found on PATH" >&2
    exit 1
fi
SRC="$(cd "$(dirname "$GCC")/.." && pwd)/arm-eabi/lib/gnat/$BASE"
if [ ! -f "$SRC/runtime_build.gpr" ]; then
    echo "stock runtime not found: $SRC" >&2
    exit 1
fi

# expect FILE PATTERN: stop unless PATTERN matches exactly one line.
expect() {
    n="$(grep -c -F -- "$2" "$1" || true)"
    if [ "$n" != "1" ]; then
        echo "build-rts.sh: expected one line \"$2\" in $1, found $n" >&2
        exit 1
    fi
}

# First run: copy the stock sources. adalib/ and obj/ are rebuilt here,
# and the installed gnat_user/ is not used, so leave all three behind.
if [ ! -f "$DEST/runtime_build.gpr" ]; then
    mkdir -p "$DEST"
    for f in "$SRC"/*; do
        case "$(basename "$f")" in
            adalib|obj|gnat_user) ;;
            *) cp -r "$f" "$DEST/" ;;
        esac
    done
    mkdir -p "$DEST/gnat_user"

    # Name the runtime's multi-part file names (i-stm32-rcc.ads and the
    # like) explicitly. gprbuild 26 on Windows does not accept that
    # i-stm32-rcc.ads holds Interfaces.STM32.RCC and skips those
    # sources, leaving them out of libgnat.a; an explicit Spec naming
    # exception overrides that. The unit name is read from each file.
    EXC=""
    for f in "$DEST"/gnat/[agis]-*-*.ads; do
        [ -e "$f" ] || continue
        unit="$(grep -m1 -E '^(private +)?package +[A-Za-z0-9_.]+' "$f" |
                sed -E 's/^(private +)?package +([A-Za-z0-9_.]+).*/\2/')"
        [ -n "$unit" ] || continue
        EXC="$EXC     for Spec (\"$unit\") use \"$(basename "$f")\";\n"
    done
    if [ -n "$EXC" ]; then
        expect "$DEST/runtime_build.gpr" 'for Spec_Suffix ("Asm_CPP") use ".inc";'
        awk -v exc="$EXC" '
            { print }
            /for Spec_Suffix \("Asm_CPP"\) use ".inc";/ { printf "%s", exc }
        ' "$DEST/runtime_build.gpr" > "$DEST/runtime_build.gpr.new"
        mv "$DEST/runtime_build.gpr.new" "$DEST/runtime_build.gpr"
    fi
fi

# Board files. Each is written to a temporary file and replaces the
# gnat_user/ copy only if it differs, so an unchanged file keeps its
# timestamp and does not trigger a recompile.

# install_if_changed NEW TARGET
install_if_changed() {
    if cmp -s "$1" "$2"; then
        rm -f "$1"
    else
        mv "$1" "$2"
    fi
}

OPA="$SRC/gnat/s-bbbopa.ads"
expect "$OPA" "HSE_Clock_Frequency : constant := 25_000_000;"
sed 's/HSE_Clock_Frequency : constant := 25_000_000;/HSE_Clock_Frequency : constant := 8_000_000;  -- NUCLEO-F767ZI/' \
    "$OPA" > "$DEST/gnat_user/s-bbbopa.ads.new"
install_if_changed "$DEST/gnat_user/s-bbbopa.ads.new" "$DEST/gnat_user/s-bbbopa.ads"

PLL="$SRC/gnat/setup_pll.adb"
expect "$PLL" "HSE_Bypass      : constant Boolean := False;"
expect "$PLL" "RCC_Periph.CR.HSEON := 1;"
expect "$PLL" "RCC_Periph.CR.HSEBYP := (if HSE_Bypass then 1 else 0);"
sed 's/HSE_Bypass      : constant Boolean := False;.*/HSE_Bypass      : constant Boolean := True;  -- NUCLEO-F767ZI/' "$PLL" |
awk '
    held != "" {
        if ($0 ~ /RCC_Periph\.CR\.HSEBYP := \(if HSE_Bypass/) {
            print; print held; held = ""; swapped = 1; next
        }
        print held; held = ""
    }
    /RCC_Periph\.CR\.HSEON := 1;/ { held = $0; next }
    { print }
    END { if (held != "") print held; if (!swapped) exit 1 }
' > "$DEST/gnat_user/setup_pll.adb.new" || {
    echo "build-rts.sh: HSEBYP line does not directly follow HSEON in $PLL" >&2
    exit 1
}
install_if_changed "$DEST/gnat_user/setup_pll.adb.new" "$DEST/gnat_user/setup_pll.adb"

# Newer runtimes (GNAT 16) read LIBRARY_VERSION from the environment with
# no default. It only names a shared library; this build is static, so
# the GCC major version is as good a value as any.
GNAT_MAJOR="$(arm-eabi-gcc -dumpversion | cut -d. -f1)"
GPR_ARGS="--target=arm-eabi -XLIBRARY_VERSION=$GNAT_MAJOR -q -j0"

if [ -f "$DEST/ravenscar_build.gpr" ]; then
    gprbuild $GPR_ARGS -P "$DEST/ravenscar_build.gpr"
else
    gprbuild $GPR_ARGS -P "$DEST/runtime_build.gpr"
fi
