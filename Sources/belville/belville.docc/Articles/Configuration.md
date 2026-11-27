# Configuration

All configuration definitions and values.

## Overview

Belville's configuration file is YAML supplied as the only command line argument, but some
high-level keys can also be provided as environment variables - the naming convention is uppercase
the key and replace periods with underscores. For example, `NTSKE_CERT_FILE` matches the
configuration key `ntske.cert_file`. The environment variable will take precedence over the
configuration file.

If there's no configuration file, belville will start with defaults serving plain NTP on all
interfaces on UDP 123, with no NTS or upstream synchronisation. Startup will fail if the process
lacks privilege to bind to port 123, which requires either root or `CAP_NET_BIND_SERVICE`.

> Note: Whilst this project uses [swift-configuration](https://github.com/apple/swift-configuration)
> for configuration data models which can support other formats (such as JSON), at time of writing
> it does not support arrays or nested structures. To support the required data structures, we nest
> YAML inside YAML which is not ideal, but permits a model where a single configuration file is
> possible.

### Example Configuration

#### Minimal NTP server

A very minimal server configuration might look like:

```yaml
ntp_server:
  host: "::"
  stratum: 1
  local_stratum: false
  local_stratum_dispersion: 0.01
```

This would fall back to using defaults, thus the service would start listening to UDP 123, serving
NTP versions 4 and 5 with UTC timescale.

#### NTP, NTS with upstream synchronisation

This is an example of a more complete server, using two servers for upstream - one with NTS support,
the other without, in addition to starting an NTS-KE service.

```yaml
# NTP Server
ntp_server:
  host: "::"
  port: 123
  stratum: 2
  enabled_versions: [4, 5]
  timescale: "UTC"
  min_poll: 6
  max_threads: 4
  max_dispersion: 1.0

# Upstream Synchronisation
ntp_client:
  servers:  |
    - host: "1.ntp.example"
      port: 123
    - host: "ntp-with-nts.example"
      port: 123
      nts:
        host: "ntske.ntp-with-nts.example"
        port: 4460

# NTS Key Establishment Server
ntske:
  host: "::"
  port: 4460
  cert_file: "/etc/belville/fullchain.pem"
  key_file: "/etc/belville/prikey.pem"
```

## Service Configuration

### NTP Server

The service which answers queries from downstream clients.

|                  Key                  | Default |                               Description                                |
|---------------------------------------|---------|--------------------------------------------------------------------------|
| `ntp_server.host`                     | `"::"`  | Interface to bind for incoming queries                                   |
| `ntp_server.port`                     |  123    | UDP port to listen on                                                    |
| `ntp_server.enabled_versions`         | [4, 5]  | NTP versions served, only versions 4 and 5 are currently accepted [1]    |
| `ntp_server.timescale`                | `"UTC"` | Timescale served: `UTC`, `TAI`, `UT1` or `leapSmearedUTC`                |
| `ntp_server.stratum`                  |   1     | Stratum advertised to clients when `local_stratum` is set. [2]           |
| `ntp_server.local_stratum`            | `false` | Serve as a reference with no NTP upstream.                               |
| `ntp_server.local_stratum_dispersion` |  0.01   | Seconds of uncertainty claimed for the local clock under `local_stratum` |
| `ntp_server.max_dispersion`           |  1.0    | Largest root dispersion in seconds still announced as synchronised       |
| `ntp_server.min_poll`                 |   6     | Minimum poll interval advertised to clients, as a log2 value in seconds  |
| `ntp_server.max_threads`              |   1     | Maximum number of threads the server may use                             |

1: When version 4 is included, the timescale **must** be set to `UTC`, or version 4 requests will be dropped.
2: When `local_stratum` is set, if no `stratum` value is also set, the stratum will be set to 1. If
`local_stratum` is _not_ set, then `stratum` is ignored.

### NTP Client

Upstream synchronisation. Setting `ntp_client.servers` will enable synchronisation of local clock,
with it absent the clock will not be updated.

|               Key                | Default  |                          Description                           |
|----------------------------------|----------|----------------------------------------------------------------|
| `ntp_client.servers`             | required | Nested YAML comprising of the list of upstream endpoints below |
| `ntp_client.supported_version`   |    4     | NTP version offered upstream, either 4 or 5.                   |
| `ntp_client.version_upgrade`     |   true   | With supported_version 4, ask servers to upgrade to version 5  |
| `ntp_client.timescale`           | `"UTC"`  | Timescale requested from upstream, must be UTC if version 4.   |
| `ntp_client.max_threads`         |    1     | Threads the client may use                                     |

#### Upstream Endpoints

Each entry of the `ntp_client.servers` list. Note that `pollInterval` is a plain number of seconds
rather than a log2 value, unlike the poll intervals elsewhere.

|      Key       |   Default    |                                Description                                 |
|----------------|--------------|----------------------------------------------------------------------------|
| `host`         |   required   | Hostname, or a literal IPv4 or IPv6 address                                |
| `port`         |   required   | UDP port of the upstream server                                            |
| `pollInterval` |     64       | Starting poll interval in seconds, a server may ask us to adjust it        |
| `nts`          |    unset     | NTS-KE details for this server, comprising of the four keys below          |
| `nts.host`     | the NTP host | Host of the NTS-KE service                                                 |
| `nts.port`     |    4460      | TCP port of the NTS-KE service                                             |
| `nts.caCerts`  |    empty     | PEM encoded certificates to trust in addition to the system store          |
| `nts.caFiles`  |    empty     | Paths to PEM encoded certificates to trust in addition to the system store |

### NTS Key Establishment Server

The presence of `ntske.cert_file` is what starts the NTS-KE service. TLS is pinned to a minimum of
1.3, and the AEAD algorithm and next protocol lists are not yet configurable.

|        Key        |   Default   |                      Description                      |
|-------------------|-------------|-------------------------------------------------------|
| `ntske.host`      |   `"::"`    | Interface to bind for key establishment               |
| `ntske.port`      |   4460      | TCP port to listen on                                 |
| `ntske.cert_file` |  required   | Path to the PEM encoded certificate chain             |
| `ntske.key_file`  |  required   | Path to the PEM encoded private key                   |
| `ntske.alpn`      | `"ntske/1"` | TLS application-layer protocol negotiation identifier |

## Hardware-based Configuration

### PPS

For sub-second synchronisation with a pulse-per-second source, PPS can be enabled on operating
systems where it is supported (currently only Linux). The default configuration values should be
appropriate for deployments acquiring a PPS signal from a GNSS receiver.

> Note: When a system has more than one PPS device, the device identifier is not guaranteed to be
> stable over reboots. Check which device is which with `cat /sys/class/pps/pps*/name`, and consider
> using a udev symlink instead of relying on the device number.

|                   Key                     |   Default   |                  Description                       |
|-------------------------------------------|-------------|----------------------------------------------------|
| `ntp_client.pps.device`                   |  required   | Path to the device (e.g. `/dev/pps0`)              |
| `ntp_client.pps.correction_nanoseconds`   |      0      | Fixed correction to apply to the time based on     |
| `ntp_client.pps.jitter_seconds`           |    1e-6     | Standard deviation of timestamping each pulse      |
| `ntp_client.pps.accuracy_seconds`         |    1e-6     | Accuracy of the reference pulses (1 µs)            |
| `ntp_client.pps.precision_log2_seconds`   |    -23      | Reported precision as power of 2 seconds           |
| `ntp_client.pps.arming_threshold_seconds` |    0.05     | Largest dispersion which identifies the second [2] |
| `ntp_client.pps.fetch_interval_seconds`   |    0.5      | Interval to fetch time from the PPS source         |
| `ntp_client.pps.pulse_timeout_seconds`    |     10      | Timeout if no PPS signal is received               |
| `ntp_client.pps.reference_id`             |    `PPS`    | Reference ID for what drives the pulses, e.g. `GPS` |

## NTP Client Tuning Parameters

Belville exposes every parameter of its synchronisation algorithms. These rarely need changing, and
the terms used in the tables below are explained in <doc:Synchronisation>.
To set one, include it in the configuration file e.g.:

```yaml
source:
  poll_interval_min: 4

synchronisation:
  warn_on_jump: true
  startup_step_panic_threshold:
    forward_seconds: 900.0

kalman:
  slew_minimum_duration: 8.0
```

> Warning: Changing these values can impact not only of the precision and accuracy of your system
> time, but also potentially impact upstream servers and downstream clients.
> Please make adjustments with thought and care.

### Source Polling

Poll intervals are log2 values in seconds, so 4 is 16 seconds and 10 is 1 024 seconds.

|             Key                | Default | Description                                   |
|--------------------------------|---------|-----------------------------------------------|
| `source.poll_interval_min`     |    4    | Shortest interval a source may be polled at   |
| `source.poll_interval_max`     |   10    | Longest interval a source may be polled at    |
| `source.initial_poll_interval` |    4    | Interval used before the filter has adapted   |
| `source.poll_retry_interval`   |    3    | Seconds to wait before retrying a failed poll |

### Synchronisation Safety

The panic thresholds set how far the clock may be adjusted. When a proposed correction exceeds one,
we refuse the adjustment and report a fault rather than applying it, because a wildly wrong
correction is worse than a clock that is merely late. Start-up is separated out because the very
first correction after boot is legitimately large (the machine may have been powered off for months)
while the same movement later almost certainly means a source has gone wrong. An unset bound means
there is no limit in that direction, and each threshold defines a "forward" and "reverse" boundary.

|                              Key                                | Default | Description                                         |
|-----------------------------------------------------------------|---------|-----------------------------------------------------|
| `synchronisation.minimum_agreeing_sources`                      |   3     | Sources that must agree before the clock is steered |
| `synchronisation.warn_on_jump`                                  | `true`  | Log a warning when a large jump is applied          |
| `synchronisation.accumulated_step_panic_threshold_seconds`      |  unset  | Total permitted movement over the process lifetime  |
| `synchronisation.startup_step_panic_threshold.forward_seconds`  |  unset  | Largest forward step allowed at start up            |
| `synchronisation.startup_step_panic_threshold.backward_seconds` |  unset  | Largest backward step allowed at start up           |
| `synchronisation.single_step_panic_threshold.forward_seconds`   |  unset  | Largest forward step allowed in one adjustment      |
| `synchronisation.single_step_panic_threshold.backward_seconds`  |  unset  | Largest backward step allowed in one adjustment     |
| `synchronisation.consensus_loss_warning_seconds`                |  2048   | Longest duration that consensus may be absent       |

### Kalman Filter

|                 Key                    | Default | Description                                                               |
|----------------------------------------|---------|---------------------------------------------------------------------------|
| `kalman.precision_low_probability`     |   1/3   | Probability bound below which the precision estimate is decreased         |
| `kalman.precision_high_probability`    |   2/3   | Probability bound above which the precision estimate is increased         |
| `kalman.precision_hysteresis`          |   16    | Hysteresis when changing the precision estimate                           |
| `kalman.precision_minimum_weight`      |   0.1   | Lower bound on the precision estimate's effect before it may be decreased |
| `kalman.poll_interval_low_weight`      |   0.4   | Measurement contribution below which the poll interval is increased       |
| `kalman.poll_interval_high_weight`     |   0.6   | Measurement contribution above which the poll interval is decreased       |
| `kalman.poll_interval_hysteresis`      |   16    | Hysteresis when changing the poll interval                                |
| `kalman.poll_interval_step_threshold`  |   1e-6  | Outlier probability that prompts more frequent measurement                |
| `kalman.delay_outlier_threshold`       |   5.0   | Standard deviations above which a high-delay measurement is rejected      |
| `kalman.initial_wander`                |   1e-8  | Initial estimate of clock wander, in s/s²                                 |
| `kalman.initial_frequency_uncertainty` | 100e-6  | Initial uncertainty of frequency difference, in s/s                       |
| `kalman.maximum_source_uncertainty`    |  0.250  | Seconds of source uncertainty beyond which it is disregarded [3]          |
| `kalman.range_statistical_weight`      |   2.0   | Weight of statistical uncertainty when constructing overlap ranges        |
| `kalman.range_delay_weight`            |  0.25   | Weight of delay uncertainty when constructing overlap ranges              |
| `kalman.steer_offset_threshold`        |   2.0   | Standard deviations the offset must reach before correcting               |
| `kalman.steer_offset_leftover`         |   1.0   | Standard deviations remaining after an offset correction                  |
| `kalman.steer_frequency_threshold`     |   0.0   | Standard deviations the frequency estimate must reach before correcting   |
| `kalman.steer_frequency_leftover`      |   0.0   | Standard deviations remaining after a frequency correction                |
| `kalman.step_threshold`                |  0.010  | Offset in seconds beyond which the clock is stepped rather than slewed [1]|
| `kalman.slew_maximum_frequency_offset` |  200e-6 | Maximum frequency offset during a slew, in s/s                            |
| `kalman.slew_minimum_duration`         |   8.0   | Minimum duration of a slew, in seconds                                    |
| `kalman.maximum_frequency_steer`       |  495e-6 | Absolute maximum frequency correction, in s/s                             |
| `kalman.ignore_server_dispersion`      | `false` | Ignore a server's advertised dispersion when synchronising                |
| `kalman.meddling_threshold`            |   5.0   | Seconds of clock movement the filter cannot account for                   |
| `kalman.maximum_periodic_disagreement` |   0.05  | Seconds a source's offset may be outside agreed interval and still usable.|

1: `kalman.step_threshold` should not be set to a value exceeding `synchronisation.*_panic_threshold` values.

2: `kalman.maximum_periodic_disagreement` and `ntp_client.pps.arming_threshold_seconds` answer the
same question — how close the clock must be for a pulse to be marking the second it appears to mark
— one at startup and the other on every selection. Set them to the same value whenever PPS + NTP is
being used. If the two values are not identical, a source can arm successfully and then be excluded
from every consensus that follows.

3: `kalman.maximum_source_uncertainty` is measured against a source's whole interval, which is made
up of its statistical spread, its measured delay, and the root dispersion. A server declaring more
dispersion than this limit is therefore disregarded.