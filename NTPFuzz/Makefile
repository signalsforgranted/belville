.PHONY: build

# I really want to use Apple's container service, however in development it was
# really a struggle to get it work with many small issues - waiting for builder
# would take minutes (and go nowhere), image pulling would also drag out unless
# intervened and "container image pull" was run before the image was built, etc.
# Maybe we'll change it in the future...
CI_RUNTIME=docker

build:
	@cd ../ && ${CI_RUNTIME} build --no-cache -t ntpfuzz -f NTPFuzz/Dockerfile .

shell:
	@${CI_RUNTIME} run --rm -it ntpfuzz /bin/bash
