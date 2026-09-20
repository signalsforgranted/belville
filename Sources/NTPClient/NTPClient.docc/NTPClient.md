# ``NTPClient``

Make NTP requests and synchronise a system clock

## Overview

For people looking to embed NTP synchronisation into an existing application or don't want to use the `arnold` executable, this interface provides the means to query, and optionally synchronise the system clock.

There's two ways to acquire time:

- **One-shot** - ``NTPClient/query(clientCookie:)`` sends a single request and returns what the
  server replied. The system clock is __never__ touched.

- **Synchronisation** — ``NTPClient/synchroniser(setClock:)`` returns a service which polls every
  configured source, combines their measurements, and optionally disciplines the local clock.

## Discussion

TODO: Discuss the inteface

## Topics

### Essentials

- ``NTPClient``
- ``NTPClientConfiguration``
- ``NTPClientResponse``

### Configuring Servers

- ``NTPServerEndpoint``
- ``NTPClientOptions``

### Configuring a PPS Source

- ``PPSEndpoint``

### Synchronising the Clock

- ``NTPSynchronisation``
- ``NTPSynchroniser``
- ``PPSSynchroniser``
- ``SystemClock``
- ``QueryOnlyClock``

### Sending and Receiving

- ``NTPConnection``
- ``NTPClientProcessor``
- ``NTPQuerier``

### Errors

- ``NTPClientError``
- ``NTPClientErrors``
- ``NTPClientConfigurationError``
- ``NTPClientConfigurationErrors``
- ``SystemClockError``
- ``SystemClockErrors``