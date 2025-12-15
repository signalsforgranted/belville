.PHONY: shell

# Name of the container runtime command line tool to use
CONTAINER=docker
SWIFT_VERSION=6.2.3

# sys_ptrace is enabled as it's required to make the REPL work, which is useful in debug.
shell:
	@cd .. && ${CONTAINER} run --cap-add sys_ptrace --rm -it -v ${PWD}/../:/usr/src/app swift:${SWIFT_VERSION} /bin/bash
