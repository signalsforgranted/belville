# NTP Versions

How belville handles various NTP versions, and how they differ.

## Overview

Belville supports two versions of NTP. NTPv4, defined in [RFC
5905](https://www.rfc-editor.org/rfc/rfc5905), is what almost every NTP client and server in use
today implements. NTPv5 is its successor, still being developed as a draft standard. Belville tries
to be running the latest version of the draft. NTPv5 is belville's primary focus, and NTPv4 to
support migration.

### Handling Requests

The server answers each request in the version it was sent in. Which versions are answered is set
by `ntp_server.enabled_versions`, and both are enabled by default.

NTPv4 can only carry UTC. If `ntp_server.timescale` is set to anything else, belville logs a warning
at startup and drops every NTPv4 request. NTPv5 requests are only answered when they ask for the
configured timescale.

### Upgrading from NTPv4 to NTPv5

Most servers don't understand NTPv5 yet, so a client can't simply send NTPv5 requests and expect an
answer. Instead, with `ntp_client.supported_version` set to 4 (the default) and
`ntp_client.version_upgrade` enabled (also the default), belville's client sends NTPv4 requests
carrying a marker value, `NTP5DRFT`, in the reference timestamp field. A server that also supports
NTPv5 returns the same value in its response, and the client switches to NTPv5 for that server.

If the first two NTPv5 requests after switching receive no valid response, the client returns to
NTPv4 and sends 256 requests without the marker before trying again. Once a valid NTPv5 response has
been received, the client stays on NTPv5. A server that never returns the marker continues to be
used over NTPv4, and every request to it carries the marker.

Clients using NTS skip this negotiation, as the version is agreed during the NTS key exchange.

Set `ntp_client.version_upgrade` to `false` to send plain NTPv4 requests, for example to a server
known to mishandle the marker. Set `ntp_client.supported_version` to 5 to send only NTPv5.

> Warning: A server with version 4 disabled cannot be reached by clients that start with NTPv4,
> including belville's own client with default settings: their first requests are dropped, so they
> never see the marker returned and never switch to NTPv5. A server with version 5 disabled still
> answers these requests, but without returning the marker, so its clients stay on NTPv4.

### What an NTPv4 Response Contains

NTPv4 responses carry some fields NTPv5 doesn't, and represent others differently.

- **Reference ID:** Identifies what the server is synchronised to. When synchronised from an
  upstream NTP server, this is that server's IPv4 address, or for an IPv6 server the first four
  octets of the MD5 hash of its address. Under `ntp_server.local_stratum` it is `LOCL`. When
  unsynchronised it is zero.
- **Reference timestamp**: When the server's clock was last corrected. Belville uses the time
  of the last update made by its clock controller. Under `ntp_server.local_stratum` it is the time
  the request was received, and when unsynchronised it is zero.
- **Leap indicator**: In NTPv4, a value of 3 means the server is unsynchronised. A synchronised
  belville that has no information about upcoming leap seconds therefore sends 0, meaning no leap
  second is scheduled.
- **Stratum**: Zero when unsynchronised, in both versions.
- **Poll**: The larger of the client's own poll interval and `ntp_server.min_poll`.
- **Root delay** and **root dispersion**: NTPv4 carries these with a resolution of about 15
  microseconds and a range of about 18 hours, where NTPv5 uses about 3.7 nanoseconds and 16
  seconds. Belville rounds both up so that the advertised error is never understated.
