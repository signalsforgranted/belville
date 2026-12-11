# Belville

Belville is an NTP and NTS client and server that exposes both executables to deploy and run
services, but also APIs for embedding inside other projects which require time acquisition and
synchronisation. At present the focus is on support NTP version 5, however older versions may be
supported in future.

This project is named after [Ruth Belville](https://en.wikipedia.org/wiki/Ruth_Belville), otherwise
known as the Greenwich Time Lady, who synchronised her pocket watch from the Greenwich Observatory
and synchronised other people's clocks as a service.

## Building and Running

> [!WARNING]
> This code is currently considered pre-release and **must not** be used for serving time publicly.

Building the project is as simple `swift build`, however do note that the release configuration
should be preferred when performing any non-debug work as debug versions can be considerably less
performant and accurate. Currently only Linux and macOS are supported.

## Testing and Development

Unit tests are present and coverage is monitored but not strongly enforced. These tests must not
require network connectivity, or attempt to modify the local system clock. You can run the tests
with `swift test`.

### Benchmarking

The `Benchmarking` directory contains tooling for performing measurements of both client and server
to validate the precision, jitter, and accuracy. This is not a measurement of throughput or
capacity. Please see the [README](Benchmarking/README.md) for more details.

### Fuzzing

A fuzzing harness is present in the `FuzzTests` subdirectory, please read its
[README](FuzzTests/README.md) for more information.

## Attribution and License

Copyright 2025-, the Belville authors.

Unless otherwise stated this project is licensed under the Apache License, Version 2.0 (the
"License"); you may not use this file except in compliance with the License. You may obtain a copy
of the License at

    http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software distributed under the License is
distributed on an "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or
implied. See the License for the specific language governing permissions and limitations under the
License.

Where indicated portions of the code are extracted from the
[swift-ntp](https://github.com/apple/swift-ntp) project and are Copyright Apple Inc. and the
SwiftNIO project authors, also licensed under the Apache License, Version 2.0.

Where indicated parts of this code are translations from the
[ntpd-rs](https://github.com/pendulum-project/ntpd-rs/) project and are copyright Trifecta Tech
Foundation, Tweede Golf, and Contributors, also licensed under the Apache License Version 2.0 and
MIT License.
