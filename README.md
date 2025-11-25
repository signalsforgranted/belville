# Belville

This project aims to support NTP version 5 (currently in active development), but also support other capabilities such as NTS or other future time protocols. Full support for older versions of NTP may also happen if required but is not a priority.

This project aims to be aligned with Apple's SwiftNIO projects, using much of the same structure and approaches.

## Benchmarking

A basic set of benchmarks are provided to observe performance and measure any changes, it can be run simply with the following command from in the Benchmarks folder:

```bash
swift package benchmark
```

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
