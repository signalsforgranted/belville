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

// Expose the kernel's pulse-per-second (PPS) interface via `ioctl`, as Swift can't call it directly.
// The interface provided by pps-tools exposes the same functions, but we don't use it here as it's
// shipped as a package which end users would have to install, instead of just depending on libc.

#if defined (__linux__)
#include <linux/pps.h>
#include <sys/ioctl.h>

static inline int belville_pps_fetch(int fd, struct pps_fdata *data) {
    return ioctl(fd, PPS_FETCH, data);
}

static inline int belville_pps_getcap(int fd, int *caps) {
    return ioctl(fd, PPS_GETCAP, caps);
}

static inline int belville_pps_getparams(int fd, struct pps_kparams *params) {
    return ioctl(fd, PPS_GETPARAMS, params);
}

static inline int belville_pps_setparams(int fd, struct pps_kparams *params) {
    return ioctl(fd, PPS_SETPARAMS, params);
}

#endif // defined (__linux__)
