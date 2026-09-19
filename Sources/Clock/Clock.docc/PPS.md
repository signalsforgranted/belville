# PPS

Pulse-per-second synchronisation

## Overview

Pulse-per-second is a square-wave pulse used for synchronisation. It begins with a leading (or
"rising") edge at the start of the second, followed by a trailing or "falling" edge typically 100
milliseconds later, and repeats every second. A pulse doesn't transmit time information such as the
current date, but it can be used for sub-second synchronisation and can be combined with other
sources for providing NTP services such as using GPS or, even NTP with PPS.

Belville use the leading edge when synchronising, as the trailing edge or its offset may not always
be accurately reported.

> Note: Belville only supports PPS with Linux at present, however the interfaces can be expanded to
>       other operating systems in the future. 

PPS can be used alongside NTP sources - NTP establish which second it is along with other
information (such as leap second status), and the pulses from PPS disciplines the sub-second part of
the clock. This can be enabled with the `ntp_client.pps` configuration keys, and needs at least one
NTP source.

## Topics

- ``PPSSource``
- ``PPSPulse``
- ``PPSCapabilities``

### Linux-specific

- ``PPSCharacterDevice``
