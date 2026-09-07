#!/bin/bash
# ──────────────────────────────────────────────────────────────────────────────────────────────── #
#   ┌────────────────┐
#   │   11  12  1    │  This source file is part of the Belville Project.
#   │  10    |    2  │  Copyright 2025- the Belville authors.
#   │  9     @ -- 3  │
#   │   8        4   │  Licensed under Apache License v2.0.
#   │    7  6  5     │
#   └────────────────┘
#  SPDX-License-Identifier: Apache-2.0
# ──────────────────────────────────────────────────────────────────────────────────────────────── #

# Generate the license boilerplate (like you see above).
# TODO: Support non-swift code, at present Bash, Python, C etc are hand-cranked.

set -euo pipefail

# Work across all source code, including fuzz tests, benchmarks, etc.
SRC_DIR="../"
FILE_PATTERN="*.swift"
LICENSE_FILE="./LICENSE_HEADER.txt"

help() {
    echo "Add/update software license header to all files.\n\n"
    exit 0;
}

while getopts ":d:h:l:p" opt; do
    case "$opt" in
        d) SRC_DIR="$OPTARG" ;;
        p) FILE_PATTERN="$OPTARG" ;;
        l) LICENSE_FILE="$OPTARG" ;;
    esac
done

if [[ ! -f "$LICENSE_FILE" ]]; then
  echo /etc/stderr "Missing license file, exiting" 1>&2 && exit 1;
fi

LICENSE_LINES=$(wc -l < "$LICENSE_FILE");
LICENSE=$(cat "$LICENSE_FILE");

strip_existing_header() {
    awk '
        state == 0 && /^\/\// {
            block = block $0 "\n"
            if ($0 ~ /SPDX-License-Identifier/) spdx = 1
            next
        }
        state == 0 { if (spdx) state = 1; else { printf "%s", block; state = 2 } }
        state == 1 && /^[[:space:]]*$/ { next }
        state == 1 { state = 2 }
        { print }
        END { if (state == 0 && !spdx) printf "%s", block }
    ' "$1"
}

while IFS= read -r -d '' file; do
    existing_header=$(head -n "$LICENSE_LINES" "$file")
    if [[ "$existing_header" == "$LICENSE" ]]; then
        continue
    fi
    tmp_file=$(mktemp)
    cat "$LICENSE_FILE" > "$tmp_file"
    echo "" >> "$tmp_file"
    strip_existing_header "$file" >> "$tmp_file"
    cat "$tmp_file" > "$file" && rm "$tmp_file"
done < <(find "$SRC_DIR" -type f -name "$FILE_PATTERN" -not -path "*/.build/*" -print0)
