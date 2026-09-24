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

.PHONY: build clean fuzz seed minimise

# Name of the fuzz test to perform by default NTP.
TARGET ?= NTPFuzz

# Maximum time to run a fuzz. Kept low in development.
MAX_TIME ?= 60

# Number of fuzzers to run concurrently
JOBS ?= 1

# Folder where fuzz executables live.
BIN_DIR = ./.build/debug

# Fixtures directory - Containing known good examples.
FIXTURES_DIR ?= ../Tests/NTPTests/Fixtures

# Seed directory - Contains various synthetic examples which should expand coverage
SEEDS_DIR = Seeds/${TARGET}

# Directory of corpus (fuzz state)
CORPUS_BASE = Corpus/${TARGET}
CORPUS_DIR = ${CORPUS_BASE}/

# Failure directory
FAILCASES_DIR = FailCases/${TARGET}/

# Dictionary
DICT = Dictionaries/${TARGET}.dict

# Flags when doing a merge of fuzz data
MERGE_FLAGS = -print_funcs=0 -timeout=10 -max_len=2048

# Fuzz run flags:
# -print_funcs prevents libFuzzer forking the symboliser, which can hang.
# -timeout is overridden, because anything which takes 10 seconds in our use case is probably broken.
FUZZ_FLAGS = -print_funcs=0 \
        -print_final_stats=1 \
        -timeout=10 \
        -fork=${JOBS} \
        -max_len=2048 \
        -max_total_time=${MAX_TIME} \
        -artifact_prefix=${FAILCASES_DIR} \
        $(if $(wildcard ${DICT}),-dict=${DICT},)

# SWIFT_BACKTRACE: On Linux, Swift's backtracker appears to handle SIGILL before libFuzzer gets it,
#                  disabling it lets libFuzzer write out data itself.
# FUZZ_RECORD_PATH: On Apple arm64, a Swift trap raises SIGTRAP (which libFuzzer doesn't handle), so
#					FuzzHarness intercepts and writes the last input out so it's not lost.
FUZZ_ENV = SWIFT_BACKTRACE=enable=no \
	  FUZZ_RECORD_PATH=${FAILCASES_DIR}last-input.bin

# Create required directories if they don't exist, and build the swift project.
build:
	@mkdir -p ${CORPUS_DIR} ${FAILCASES_DIR}
	@swift build -c debug --sanitize=fuzzer \
	    -Xswiftc -Xllvm -Xswiftc -sanitizer-coverage-pc-table \
	    -Xcc -mllvm -Xcc -sanitizer-coverage-pc-table

# Sometimes builds get broken when configuration changes, clean up
clean:
	@rm -rf .build

# Run the fuzzer, pointing it towards the corpus
fuzz: build
	@${FUZZ_ENV} ${BIN_DIR}/${TARGET} ${CORPUS_DIR} ${FUZZ_FLAGS}

# Populate test fixtures into the corpus
seed: build
	@${REPLAY_ENV} ${BIN_DIR}/${TARGET} -merge=1 ${CORPUS_DIR} ${SEEDS_DIR} ${FIXTURES_DIR} ${MERGE_FLAGS}

# Prune the corpus to the smallest set whilst preserving coverage
minimise: build
	@rm -rf ${CORPUS_BASE}.new && mkdir -p ${CORPUS_BASE}.new
	@${REPLAY_ENV} ${BIN_DIR}/${TARGET} -merge=1 ${CORPUS_BASE}.new ${CORPUS_DIR} ${MERGE_FLAGS}
	@rm -rf ${CORPUS_BASE} && mv ${CORPUS_BASE}.new ${CORPUS_BASE}
