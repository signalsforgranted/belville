# Fuzz Testing

To build with a version of swift > 6.2.3:

```bash
swift build -c debug --sanitize=fuzzer
```

To run:
```
./.build/debug/NTPFuzz FailCases/
```
