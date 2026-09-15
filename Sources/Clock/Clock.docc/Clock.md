# ``Clock``

Thin wrappers over the operating system's clock and time system calls.

## Overview

Adjusting the system clock requires privilege, specifically `CAP_SYS_TIME` on Linux.
Every function that changes clock state throws rather than trapping when the
underlying system call fails.

## Topics

### Reading and Setting the Clock

- ``Clock``

### Disciplining the Clock

- ``TimeX``

### Errors

- ``TimeXError``
- ``TimeXErrors``

### Hardware

- <doc:PPS>