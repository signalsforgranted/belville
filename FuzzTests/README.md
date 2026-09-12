# Fuzz Testing

Fuzz testing is used within this project to prevent crashes based on input, like parsing NTP or
NTS messages, but not command line input or configuration.

Each test has several sub-folders matching its name set up:

* `Sources/` - Each executable running code
* `Corpus/` - Holding of fuzz state
* `FailCases/` - Specific examples of cases where a crash, stall, memory leak has been found

## Building

Fuzz testing depends on a swift build with [libFuzzer](https://llvm.org/docs/LibFuzzer.html)
included, which is not included with the Apple/Xcode toolchain. Running `make build` should result
in a successful build.

## Running

Supply the specific test name as the variable TARGET and run the fuzz task:

```bash
TARGET="NTPFuzz" make fuzz
```