# ``belville``

An NTP server, optionally protected with NTS and an included NTS-KE server.

## Overview

Belville comprises of three services, all configured from a single YAML configuration file:

### NTP Server

Answers NTP queries on UDP port 123 (by default). This is always started, and will transmit system
time to clients with valid requests. NTPv5 is supported as the primary focus, NTPv4 is included to
aid in adoption and migration.

### NTS-KE Server

Provides NTS-KE (Network Time Security Key Establishment), which performs a handshake with clients
to transmit cryptographic keys for decryption and authentication of NTP messages from the server. By
default this service is not enabled, but can be enabled if the certificate and private key
configuration parameters are provided where it will listen on TCP port 4460 unless set otherwise.

### Upstream NTP Client

NTP servers operate in a hierarchy. At the top sit servers acquiring time from a non-NTP source such
as a [GNSS](https://en.wikipedia.org/wiki/Satellite_navigation) receiver, or increasingly less
common radio or telephone based time signals; these are stratum 1. A server synchronising from a
stratum 1 server is stratum 2, one synchronising from that is stratum 3, and so on — the number
counts hops away from the reference, so a lower number is closer to it. To take a place in that
hierarchy, an NTP client runs alongside the NTP server, updating the system time and relaying its
synchronisation status to the server. Servers which send a stratum higher than 15 are signalling
that clients should not attempt to synchronise to them unless explicitly configured to.

## Topics

### Configuring belville

- <doc:Configuration>

### Synchronisation Concepts

- <doc:Synchronisation>

### NTP Versions

- <doc:Versions>