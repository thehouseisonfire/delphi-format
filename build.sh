#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p Output
cd App
fpc pascal_format.dpr -Px86_64 -Mobjfpc -Schi -CX -O3 -XXs -B -Fi../Include -Fu../lazutils -FU../Output -FE.. -opascal-format
