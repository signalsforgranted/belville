#!/bin/bash
# ============================================================================
#  This source file is part of the Belville project.
# 
#  Copyright 2025- the Belville authors.
#  Licensed under Apache License v2.0.
# 
#  See LICENSE.txt for license information.
# 
#  SPDX-License-Identifier: Apache-2.0
# ============================================================================

set -euo pipefail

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

while IFS= read -r -d '' file; do
    existing_header=$(head -n "$LICENSE_LINES" "$file");
    if [[ "$existing_header" == "$LICENSE" ]]; then
        continue;
    fi
    tmp_file=$(mktemp);
    cat "$LICENSE_FILE" > "$tmp_file";
    echo "" >> "$tmp_file"; # Add blank line between license and code
    cat "$file" >> "$tmp_file";
    mv "$tmp_file" "$file";
done < <(find "$SRC_DIR" -type f -name "$FILE_PATTERN" -not -path "*/.build/*" -print0)