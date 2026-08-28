//────────────────────────────────────────────────────────────────────────────────────────────────//
//  ┌────────────────┐
//  │   11  12  1    │  This source file is part of the Belville Project.
//  │  10    |    2  │  Copyright 2025- the Belville authors.
//  │  9     @ -- 3  │
//  │   8        4   │  Licensed under Apache License v2.0.
//  │    7  6  5     │
//  └────────────────┘
// SPDX-License-Identifier: Apache-2.0
//────────────────────────────────────────────────────────────────────────────────────────────────//

// Unfortunately the current Swift toolchain does not appear to expose various low-level time
// primitives into Swift's overlay. Here we attempt to load it in and make available for the `Clock`
// target to make use of.
#if __has_include(<sys/timex.h>)
#include <sys/timex.h>

// Many of the Apple/BSD NTP interfaces are named differently from those under Linux, here we just
// remap them as the data structures and values are near identical.
#if defined(__APPLE__)
static inline int adjtimex(struct timex *buf) {
    return ntp_adjtime(buf);
}
#define adjtimex ntp_adjtime
#define ADJ_FREQUENCY MOD_FREQUENCY
#define ADJ_STATUS MOD_STATUS
#define ADJ_ESTERROR MOD_ESTERROR
#define ADJ_MAXERROR MOD_MAXERROR
#define ADJ_NANO MOD_NANO
#endif // defined(__APPLE__)

#endif // __has_include(<sys/timex.h>)