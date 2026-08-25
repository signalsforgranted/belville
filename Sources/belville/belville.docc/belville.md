# ``belville``

An NTP server, optionally protected with NTS and an included NTS-KE server.

## Overview

Belville comprises of three services, all configured from a single YAML configuration file:

### NTP Server

Answers NTP queries on UDP 123 (by default). This is always started, and will transmit system time
to clients with valid requests. NTPv5 is supported as the primary focus, NTPv4 will eventually be
supported.

### NTS-KE Server

Provides NTS-KE (Network Time Security Key Exchange), which performs a handshake with clients to
transmit cryptographic keys for decryption and authentication of NTP messages from the server. By
default this service is not enabled, but can be enabled if the certificate and private key
configuration parameters are provided where it will listen on TCP 4660 unless set otherwise.

### Upstream NTP Client

NTP servers operate in a hierachy either acquiring time synchronisation from a non-NTP source such
as a [GNSS](https://en.wikipedia.org/wiki/Satellite_navigation) receiver or increasingly less common
radio or telephone based time signals. These servers are considered the highest stratum of the
hierarchy at stratum 1; other downstream servers are assigned increasing number of stratum and
acquire synchronisation from higher strata. To do this NTP clients are run parallel to an NTP
server, updating the system time and relaying information about their synchronisation status to the
NTP server.

## Topics

### Configuring belville

- <doc:Configuration>