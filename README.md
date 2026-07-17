# Belville

Belville aims to support NTP version 5 (currently in active development), but also support other capabilities such as NTS or other future time protocols. Full support for older versions of NTP may also happen if required but is not a priority.

This project is named after Ruth Belville, otherwise known as the Greenwich Time Lady, who synchronised her pocket watch from the Greenwich Observatory and synchronized other people's clocks as a service.

## Testing and Development

### Benchmarking

A basic set of benchmarks are provided to observe performance and measure any changes, it can be run simply with the following command from in the Benchmarks folder:

```bash
swift package benchmark
```

### Fuzzing

A fuzzing harness is the `FuzzTesting` subdirectory, please read its [README](FuzzTesting/README.md) for more information.

## License

Copyright 2025-, the Belville authors.

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

    http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.

Where indicated portions of the code are extracted from the [swift-ntp](https://github.com/apple/swift-ntp) project and are Copyright Apple Inc. and the SwiftNIO project authors, also licensed under the Apache License, Version 2.0.

Where indicated parts of this code are translations from the [ntpd-rs](https://github.com/pendulum-project/ntpd-rs/) project and are copyright Trifecta Tech Foundation, Tweede Golf, and Contributors, also licensed under the Apache License Version 2.0 and MIT License.