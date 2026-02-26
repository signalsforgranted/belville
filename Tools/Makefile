.PHONY: shell format

# Name of the container runtime command line tool to use
CONTAINER=container
SWIFT_VERSION=6.2.3

# sys_ptrace is enabled as it's required to make the REPL work, which is useful in debug.
# for Apple containers -e is not supported, but does not break running.
shell:
	@cd .. && ${CONTAINER} run --rm -it \
	-v ${PWD}/../:/usr/src/app \
	-e PS1='belville$ ' \
	-w /usr/src/app swift:${SWIFT_VERSION} \
	/bin/bash

format:
	@cd .. && swift format . --recursive --in-place