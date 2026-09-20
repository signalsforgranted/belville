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

# Set up and run a capture of time requests/responses.

set -euo pipefail

# Path to the Benchmarks/ directory, assuming run inside the repository
PROJECT_BASE="${PROJECT_BASE:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"

# Directory with implementation configuration
CONFIG_DIR="${PROJECT_BASE}/Benchmarking/Tools"

# Default folder to write out to
DATA_DIR="${PROJECT_BASE}/Benchmarking/Data"

# Path to the wynne executable
WYNNE_EXECUTABLE="${PROJECT_BASE}/Benchmarking/Client/.build/release/wynne"

# Path to the belville server
# TODO: maybe also have a server here?
BELVILLE_EXECUTABLE="${PROJECT_BASE}/.build/release/belville"

# Total number of requests the client should make in the run
CLIENT_COUNT="900"

# Time interval between requests to server (± 20%) in milliseconds
CLIENT_INTERVAL="50"

# UDP port to capture
PCAP_PORT="123"

# Network interface to capture from
PCAP_IFACE="eth0"

# Host at the other end, so we can filter out any unwanted adjacent traffic
PCAP_HOST=""

help() {
    cat <<HELP
Set up and run an NTP implementation, capturing all packets with tcpdump.
Each run has a folder created in the Data directory based on the mode and
job name.

    Usage: run.sh <MODE> [OPTIONS]

    Mode:
      client    Client capture
      server    Server capture

    Options:
      -i <iface>      Network interface to capture from (default: eth0)
      -j <job_name>   Unique name of the run (required)
      -p <udp_port>   UDP port to capture (default: 123)
      -P <host>       Host/IP of the other end, to filter capture

      Client:
      -s <host>       Host/IP of server to query
      -c <count>      Number of requests to make
      -n <interval>   Milliseconds to wait (±20% jitter) between requests
HELP
    exit 0;
}

# Determine if all the pre-requisite executables are present, bail if not.
check() {

    if [ "$EUID" -ne 0 ]; then
        echo "Error: Please run this script with sudo (NOT root)." >&2  && exit 1
    fi
    if ! command -v tcpdump >/dev/null 2>&1; then
        echo "Error: Can't find tcpdump, please install it." >&2  && exit 1
    fi
    if [[ "$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor)" != "performance" ]]; then
        echo "Error: CPU governor is not 'performance'." >&2  && exit 1
    fi
    if [[ "$MODE" == "server" && ! -x "$BELVILLE_EXECUTABLE" ]]; then
        echo "Error: no release build at $BELVILLE_EXECUTABLE" >&2  && exit 1
    fi
    if [[ "$MODE" == "client" && ! -x "$WYNNE_EXECUTABLE" ]]; then
        echo "Error: no release build at $WYNNE_EXECUTABLE" >&2  && exit 1
    fi
}

# Check the environment is good, run the benchmark, write out metadata, and clean up
run() {
    # Before we go anywhere...
    check
    if [[ -z "${JOB_NAME:-}" ]]; then
        echo "Error: -j is required!" >&2  && exit 1
    fi
    if [[ "$MODE" == "client" && -z "${SERVER_HOST:-}" ]]; then
        echo "Error: -s is required in client mode!" >&2  && exit 1
    fi

    if [[ "$MODE" == "client" ]]; then
        PCAP_HOST="${PCAP_HOST:-$SERVER_HOST}"
    fi
    PCAP_FILTER="udp port $PCAP_PORT"
    if [[ -n "$PCAP_HOST" ]]; then
        PCAP_FILTER="${PCAP_FILTER} and host ${PCAP_HOST}"
    fi
    client_timeout="$(( (CLIENT_COUNT * CLIENT_INTERVAL * 2) / 1000 + 60 ))"
    prefix="${JOB_NAME}_${MODE}"
    OUTPUT_DIR="${DATA_DIR}/${prefix}"
    PCAP_FILE="${OUTPUT_DIR}/capture.pcap"
    LOG_FILE="${OUTPUT_DIR}/tcpdump.log"
    META_FILE="${OUTPUT_DIR}/metadata.txt"

    # Create a folder to put all the files
    mkdir -p "$OUTPUT_DIR"
    chown "$SUDO_USER" "$OUTPUT_DIR"
    write_metadata
    
    # Fire off packet capture, wait until we're ready before continuing
    tcpdump -i "$PCAP_IFACE" -Z "$SUDO_USER" -j host --time-stamp-precision=nano -s 0 -n -p \
        -w "$PCAP_FILE" "$PCAP_FILTER" 2> "$LOG_FILE" &
    TCPDUMP_PID=$!
    until grep -q "listening on" "$LOG_FILE"; do
        kill -0 "$TCPDUMP_PID" 2>/dev/null || { cat "$LOG_FILE" >&2; exit 1; }
        sleep 0.1
    done

    # Fire the server or client off
    if [[ "$MODE" == "server" ]]; then
      # Configuration is copied so any changes are preserved with the run
      cp "${CONFIG_DIR}/belville.yaml" "${OUTPUT_DIR}/belville.yaml"
      "${BELVILLE_EXECUTABLE}" "${OUTPUT_DIR}/belville.yaml" > "${OUTPUT_DIR}/belville.log" 2>&1 &
      SERVER_PID=$!
      sleep 1
      kill -0 "$SERVER_PID" 2>/dev/null || { cat "$OUTPUT_DIR/belville.log" >&2; exit 1; }
      echo "Server started and ready - please start the client, then interrupt when complete."
      wait "$SERVER_PID"
    else # Client mode
        timeout "$client_timeout" "${WYNNE_EXECUTABLE}" "$SERVER_HOST" --ntp-port "$PCAP_PORT" --count "$CLIENT_COUNT" --interval "$CLIENT_INTERVAL" \
            > "${OUTPUT_DIR}/samples" 2> "${OUTPUT_DIR}/wynne.log"
    fi
}

stop_capture() {
    [[ -n "${SERVER_PID:-}" ]] && kill -TERM "$SERVER_PID" 2>/dev/null || true
    [[ -n "${TCPDUMP_PID:-}" ]] || return 0
    sleep 1
    kill -INT "$TCPDUMP_PID" 2>/dev/null || true
    wait "$TCPDUMP_PID" 2>/dev/null || true
    grep -E "packets (captured|received|dropped)" "$LOG_FILE" >> "$META_FILE"
    chown -R "$SUDO_USER" "$OUTPUT_DIR"
}
trap stop_capture EXIT

# Write out some environment metadata to file with the job, including:
# * Time of run
# * Kernel, host, and network information
# * Git HEAD, current modified files
write_metadata() {
    cat > "$META_FILE" <<META
job=$JOB_NAME
role=$MODE
date=$(date -Is)
host=$(uname -n)
kernel=$(uname -r)
commit=$(git -C "$PROJECT_BASE" rev-parse --short HEAD)
uncommitted=$(git -C "$PROJECT_BASE" status --porcelain | wc -l)
governor=$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor)
port=$PCAP_PORT
iface=$PCAP_IFACE
filter=$PCAP_FILTER
tstamp=host
precision=ns
META

    # Only the client knows the offered load and which host it queried
    if [[ "$MODE" == "client" ]]; then
        cat >> "$META_FILE" <<META
server=$SERVER_HOST
count=$CLIENT_COUNT
interval=$CLIENT_INTERVAL
META
    fi
}

# Check arguments and start process
if [[ $# -eq 0 ]]; then
    help;
fi
MODE="$1"; shift;
while getopts ":i:j:p:P:s:c:n:h" opt; do
    case "$opt" in
        i) PCAP_IFACE="$OPTARG" ;;
        j) JOB_NAME="$OPTARG" ;;
        p) PCAP_PORT="$OPTARG" ;;
        s) SERVER_HOST="$OPTARG" ;;
        c) CLIENT_COUNT="$OPTARG" ;;
        n) CLIENT_INTERVAL="$OPTARG" ;;
        P) PCAP_HOST="$OPTARG" ;;
        h) help ;;
        :)  echo "Option -$OPTARG requires an argument" >&2; exit 1 ;;
        \?) echo "Unknown option -$OPTARG" 1>&2 && exit 1 ;;
    esac
done

case "$MODE" in
    client) run ;;
    server) run ;;
    help|-h) help ;;
    *) echo "Unknown mode, use -h for help" 1>&2 && exit 1 ;;
esac
