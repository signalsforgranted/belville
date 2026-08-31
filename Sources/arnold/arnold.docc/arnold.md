# ``arnold``

Arnold is a command line NTP and NTS client, allowing you to query and synchronise time.

## Overview

Arnold queries a time server and reports the response. It has several modes, determined by the
command line arguments set:

- **One-shot** (default) - sends a single NTP requests and prints the output. System time is not
  adjusted.
- **Synchronisation** (`--sync`) - runs until interrupted, polling for time at a set interval
  reported by the server. When `--set-clock` is added, the system clock will be disciplined.
- **Handshake** (`--only-nts`) - performs a handshake with an NTS-KE, printing what was negotiated
  without making an NTP query. Useful for checking an NTS-KE server separately.

When performing synchronisation or one shot, passing in `--use-nts` will use NTS with the query,
defaulting to the same host as the NTP server specified.

### Configuration

Arnold also reads its configuration from the environment under an `ARNOLD_` prefix, but a command
line argument always overrides the matching variable.

|        Key         |   Default    |                    Description                     |
|--------------------|--------------|----------------------------------------------------|
| `ARNOLD_VERBOSE`   | `false`      | Increase logging verbosity                         |
| `ARNOLD_NTP_PORT`  | 123          | UDP port to query                                  |
| `ARNOLD_SYNC`      | `false`      | Poll continuously instead of making a single query |
| `ARNOLD_SET_CLOCK` | `false`      | Discipline the local system clock                  |
| `ARNOLD_NTS_HOST`  | the NTP host | Host of the NTS-KE service                         |
| `ARNOLD_NTS_PORT`  | 4460         | TCP port of the NTS-KE service                     |

Not all configuration variables are exposed as command line options; all synchronisation and tuning
parameters are also available when using synchronisation is enabled. The list of keys, their
meanings, and default values can be found in the documentation for the belville executable.

> Warning: Changing these settings can impact the precision and accuracy of your system time.
> Please make adjustments with thought and care.

### Output

On a successful request arnold will return information from the server, along with a series of
timestamps labelled T1-T4:

| Value | Source | When                             |
|-------|--------|----------------------------------|
|   T1  | Client | Just before the request is sent  |
|   T2  | Server | When the request arrived         |
|   T3  | Server | Just before the response is sent |
|   T4  | Client | When the response arrived        |

T1 and T4 come from the local clock, T2 and T3 from the server's. Using NTP's two-way method, we can
calculate the offset and delay with these four values.
