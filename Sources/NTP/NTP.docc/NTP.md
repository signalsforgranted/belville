# ``NTP``

Parsing and encoding NTP messages.

## Overview

## Discussion

### Epochs

Several epochs are important for us when performing calculations between various timescales:

|        Date       |    Offset     |   Epoch   |
|-------------------|---------------|-----------|
| January 1st, 1900 |             0 | NTP Era 0 |
| January 1st, 1970 | 2 208 988 800 | UNIX      |
| January 1st, 1972 | 2 272 060 800 | UTC       |

### Sub-second resolution
NTP uses a fractional value (1/2^32) to represent sub-second values, and an unsigned 32-bit integer
for whole seconds. When we convert between fractional second and integer based nanoseconds, there is a tiny amount of precision loss that occurs in the conversion.