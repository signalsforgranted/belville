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

# Lint, generate, and preview documentation for the project.

set -euo pipefail

# Base path to the project.
PROJECT_BASE="${PROJECT_BASE:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"

# Targets with public API documentation. Not all are included, those omitted include
# ClockPlatform as it's only a shim.
DOCC_TARGETS=(Clock NTP NTPClient NTPServer NTS NTSClient NTSCrypto NTSServer Sync arnold belville)

# Folder for all generated documentation
DOCS_OUTPUT_DIR="${PROJECT_BASE}/.build/documentation"

# Folder for generated manpages for executables
MAN_OUTPUT_DIR="${PROJECT_BASE}/.build/man"

# URL base path for when generating static site
DOCS_BASE_PATH="belville"

# Single target, preview only accepts one
PREVIEW_TARGET="NTP"

help() {
    cat <<HELP
    Usage: documentation.sh <COMMAND> [OPTIONS]

    Commands:
      docs      Build documentation
      lint      Report documentation formatting warnings
      site      Generate a static website
      preview   Serve a target's documentation via local web server
      manpages  Generate manpages for executables

    Options:
      -t <target>   Build target to preview
                    (default: ${PREVIEW_TARGET})
      -b <path>     Base URL path for site generation
                    (default: ${DOCS_BASE_PATH})
      -o <dir>      Output directory, default to /.build
      -h            This help information
HELP
    exit 0;
}

# Build documentation from the project base directory.
generate() {
    local output="$1"; shift;
    local targets=();
    # We have to specify each and all targets here to prevent also generating
    # documentation for dependencies, which is not needed.
    for target in "${DOCC_TARGETS[@]}"; do
        targets+=(--target "$target");
    done
    cd "$PROJECT_BASE" && swift package \
        --allow-writing-to-directory "$output" \
        generate-documentation \
        "${targets[@]}" \
        --output-path "$output" \
        "$@";
}

# Performing linting, capturing warnings thrown out
lint() {
    local log count;
    log="$(mktemp)";
    if ! generate "$DOCS_OUTPUT_DIR" > "$log" 2>&1; then
        cat "$log" 1>&2;
        rm -f "$log";
        echo "Documentation build failed!" 1>&2;
        exit 1;
    fi
    count="$(grep -cE '^warning:' "$log" || true)";
    if [[ "$count" -gt 0 ]]; then
        grep -E '^warning:' -A2 "$log" 1>&2 || true;
        rm -f "$log";
        echo "${count} warning(s) found." 1>&2;
        exit 1;
    fi
    rm -f "$log";
    echo "No documentation warnings"
}

# Generate Documentation archive
docs() {
    generate "$DOCS_OUTPUT_DIR" --enable-expiremental-combined-documentation;
    echo "Documentation archive written to ${DOCS_OUTPUT_DIR}";
}

# Generate manpages for executables
manpages() {
    mkdir -p "$MAN_OUTPUT_DIR";
    cd "$PROJECT_BASE" && swift package \
        --allow-writing-to-directory "$MAN_OUTPUT_DIR" \
        generate-manual --output-directory "$MAN_OUTPUT_DIR";
    echo "Manual pages written to ${MAN_OUTPUT_DIR}";
}

# Generate a static website with the documentation
site() {
    generate "$DOCS_OUTPUT_DIR" \
        --enable-expiremental-combined-documentation \
        --transform-for-static-hosting \
        --hosting-base-path "$DOCS_BASE_PATH";
    echo "Site written to ${DOCS_OUTPUT_DIR} with base path /${DOCS_BASE_PATH}";
}

# Run a local webserver for previewing
preview() {
    cd "$PROJECT_BASE" && swift package \
        --disable-sandbox \
        --allow-writing-to-directory "$DOCS_OUTPUT_DIR" \
        preview-documentation \
        --target "$PREVIEW_TARGET" \
        --output-path "$DOCS_OUTPUT_DIR";
}

if [[ $# -eq 0 ]]; then
    help;
fi
COMMAND="$1"; shift;
while getopts ":t:b:o:h" opt; do
    case "$opt" in
        t) PREVIEW_TARGET="$OPTARG" ;;
        b) DOCS_BASE_PATH="$OPTARG" ;;
        o) DOCS_OUTPUT_DIR="$OPTARG"; MAN_OUTPUT_DIR="$OPTARG" ;;
        h) help ;;
        \?) echo "Unknown option -$OPTARG" 1>&2 && exit 1 ;;
    esac
done

case "$COMMAND" in
    docs) docs ;;
    lint)  lint ;;
    manpages) manpages ;;
    site) site ;;
    preview) preview ;;
    help|-h) help ;;
    *) echo "Unknown command ${COMMAND}, use -h for help" 1>&2 && exit 1 ;;
esac
