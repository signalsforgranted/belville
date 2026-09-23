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

# A variety of common tools that are useful for developers developing development.

.PHONY: shell format

# Name of the container runtime command line tool to use
CONTAINER=container

# This should match what the project uses
SWIFT_VERSION=6.4.0

# Bring up a container runtime with Swift and the project.
#
# sys_ptrace is enabled as it's required to make the REPL work, which is useful in debug.
# for Apple containers -e is not supported, but does not break running.
shell:
	@cd .. && ${CONTAINER} run --rm -it \
	-v ${PWD}/../:/usr/src/app \
	-e PS1='belville$ ' \
	-w /usr/src/app swift:${SWIFT_VERSION} \
	/bin/bash

# Run swift-format across all files in the project
format:
	@cd .. && swift format . --recursive --in-place

# Ensure all source files have license boilerplate included (and up to date!)
license:
	@./license_boilerplate.sh
