# Configuration

Belville's configuration file is YAML, given as the only command line argument.

## Overview

All high-level keys can also be provided as environment variables - the naming convention is
uppercase the key and replace periods with underscores. For example, `NTSKE_CERT_FILE` matches the
configuration key `ntske.cert_file`. The environment variable will take precedence over the
configuration file.

A missing configuration file is not an error, and belville will start with a default operating plain
NTP on all interfaces on UDP 123, with no NTS and no upstream synchronisation. The service may fail
to start if there is insufficient privileges as it requires root due to privileged port.

> Note: Whilst this project uses [swift-configuration](https://github.com/apple/swift-configuration)
> for configuration data models which can support other formats (such as JSON), at time of writing
> it does not support arrays or nested structures. To support the required data structures, we nest
> YAML inside YAML which is not ideal, but permits a model where a single configuration file is
> possible.

### Example Configuration

```yaml
# NTP Server
ntp_server:
  host: "[::]"
  port: 123
  stratum: 2
  supported_version: 5
  supported_timescale: "UTC"
  polling_interval: 6
  max_threads: 4

ntp_client:
  servers:  |
    - host: "1.ntp.example"
      port: 123
    - host "ntp-with-nts.example"
      port: 123
      nts:
        host: "ntske.ntp-with-nts.example"
        port: 4460

# NTS Key Establishment Server
ntske:
  host: "[::]"
  port: 4460
  cert_file: "/etc/belville/fullchain.pem"
  key_file: "/etc/belville/prikey.pem"
```

## Tuning Parameters

Belville exposes all the parameters to tune its synchronisation algorithms via configuration.

> Warning: Changing these values can impact not only of the precision and accuracy of your system
> time, but also potentially impact upstream servers. Please adjust with thought and care.