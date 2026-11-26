#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
# FPC can reuse cached units for the sources listed with "in" in the project,
# even with -B. Use a fresh unit directory for each release build.
unit_dir=$(mktemp -d)
trap 'rm -rf -- "$unit_dir"' EXIT
cd App
fpc pascal_format.dpr -Px86_64 -Mobjfpc -Schi -CX -O3 -XXs -B -Fi../Include -Fu../lazutils -FU"$unit_dir" -FE.. -opascal-format
