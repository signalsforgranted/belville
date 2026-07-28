//============================================================================//
// This source file is part of the Belville project.
//
// Copyright 2025- the Belville authors.
// Licensed under Apache License v2.0.
//
// See LICENSE.txt for license information.
//
// SPDX-License-Identifier: Apache-2.0
//============================================================================//

// Unfortunately the current Swift toolchain does not appear to expose various
// low-level time primitives into Swift's overlay. Here we attempt to load it
// in and make available for the `Clock` target to make use of.

#if __has_include(<sys/timex.h>)
#include <sys/timex.h>
#endif