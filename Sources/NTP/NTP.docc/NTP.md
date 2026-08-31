# ``NTP``

Parsing and encoding NTP messages

## Overview

This module only handles serialisation of NTP messages on the wire. No logic, synchronisation, or
cryptography is handled here - you'll find those in `NTPClient`, `NTPServer`, `Sync` and `NTSCrypto`
respectively.

Messages can be read with ``NTPParser`` and written with ``NTPEncoder``.

## Discussion

### Epochs

An epoch is a point in time where a timescale starts counting from. Several epochs are important for
us when performing calculations between various timescales:

|        Date        |    Offset     |   Epoch   |
|--------------------|---------------|-----------|
| January 1st, 1970  | 2 208 988 800 | UNIX      |
| January 1st, 1972  | 2 272 060 800 | UTC       |
| January 1st, 1900  |             0 | NTP Era 0 |
| February 8th, 2036 |        63 104 | NTP Era 1 |

### Eras

As NTP uses a 32-bit unsigned integer for representing whole seconds, an NTP timestamp will
experience roll-over after approximately 136 years. As the first era was defined at the year 1900,
this means in 2036 the first new NTP era will commence.

### Sub-second resolution

For ``Timestamp64``, the main timestamp format, NTP represents whole seconds as an unsigned 32-bit
integer, and uses a fractional value (1/2^32) to represent sub-second values. When we convert
between fractional second and integer based nanoseconds, there is a tiny amount of precision loss
that occurs in the conversion. Other timestamp formats used to represent durations or precision such
as ``Time32`` and ``ShortTime`` also use fractional values with varying resolution.

## Topics

### Messages

- ``NTPv4Packet``
- ``NTPv5Packet``

### Reading and Writing

- ``NTPParser``
- ``NTPEncoder``

### Time Types

- ``Timestamp64``
- ``Time32``
- ``ShortTime``
- ``NTPDuration``

### Loop Detection

- ``BloomFilter``
- ``ReferenceID``
