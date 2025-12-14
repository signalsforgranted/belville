.PHONY: build

# Name of the container runtime command line tool to use
CONTAINER=docker

# When building we move to the top level as traversing to parent directories
# is not permitted inside Dockerfile.
build:
	@cd .. && ${CONTAINER} build -f Tools/Dockerfile -t belville .

# sys_ptrace is enabled as it's required to make the REPL work, which is useful in debug.
shell:
	@cd .. && ${CONTAINER} run --cap-add sys_ptrace --rm -it -v ${PWD}/../:/usr/src/app belville /bin/bash
