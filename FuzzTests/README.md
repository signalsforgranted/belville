# Fuzz Testing

Fuzz testing is used within this project to prevent crashes based on input, like parsing NTP or
NTS messages, but not command line input or configuration.

Each test has several sub-folders matching its name set up:

* `Sources/` - Each executable running code as well as a shared library for tooling
* `Corpus/` - Fuzzing working state, used by and populated by the fuzzer.
* `FailCases/` - Specific examples of cases where a crash, stall, memory leak has been found
* `Dictionaries/` - Dictionary for each target based on the payload to steer fuzzing
* `Seeds/` - Synthetic examples of inputs which should steer coverage

## Building

Fuzz testing depends on a swift build with [libFuzzer](https://llvm.org/docs/LibFuzzer.html)
included, which is not included with the Apple/Xcode toolchain. Running `make build` should result
in a successful build.

## Running

Supply the specific test name as the variable TARGET and run the fuzz task:

```bash
TARGET="NTPFuzz" make fuzz
```

### When a Crash is Found

On certain systems (namely macOS on Apple Silicon) crashes are not written out, if this happens the
input data will be written out to `FailCases/<TARGET>/last-input.bin`. **Move the file** as to
prevent it from being overwritten on the next run. You can then use this to reproduce the crash and
fix it.

Once it's fixed, please make sure there is two copies of the file in both `FailCases` _and_ `Corpus`
folders under the specific target run, and that the copy to `FailCases` is committed with a name
that reflects what part of the code it tests. Use `make minimise` afterwards so the `Corpus`
directory incorporates the change and cleans up outstanding duplication.

## Adding a New Fuzzing Target

First, add a new executable target to [Package.swift](Package.swift) and write the code for it. This
should be kept as simple as possible. Look at existing targets for inspiration.

If you have samples of "good" data such as packet captures or other inputs, add these into the
corpus by running:

```bash
TARGET="NewTarget" FIXTURES_DIR="path/to/your/samples" make seed minimise
```

This will update the corpus to include your data and reduce the corpus directory down.

