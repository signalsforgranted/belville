# How Belville Steers the Clock

An explanation of the terms used throughout the synchronisation tuning parameters.

## Overview

Belville does not simply set the clock to whatever a single server reports. Each server is treated
as a noisy source of one number — the *offset*, or how far the local clock is from the source's —
and a filter builds an estimate of both the offset and how fast the local clock is gaining or losing
against it.

> Note: Many of these concepts apply generally to all NTP implementations, but some are specific
> to our use of an NTP specific [Kalman Filter](https://en.wikipedia.org/wiki/Kalman_filter).

### Offset, Delay, and Dispersion

*Offset* is how far the local clock is from a source's, in seconds. *Delay* is the round trip
measured between sending a request and receiving the response, half of which is assumed to be the
one-way distance. *Dispersion* is uncertainty: a bound on how far wrong the time could be, which
grows on its own between measurements as the clock drifts.

### Frequency and Wander

A clock's *frequency* offset is how fast it runs relative to true time, expressed as seconds per
second (s/s) but can also be represented as parts per million (ppm). A crystal running one part per
million fast has a frequency offset of 1e-6 s/s, and gains approximately 86 milliseconds a day.
*Wander* is how much that frequency itself moves about, in seconds per second squared (s/s²), and is
largely a property of temperature and the
[oscillator](https://en.wikipedia.org/wiki/Crystal_oscillator). In non-specialist computers the
oscillator is usually quartz crystal; in more sensitive equipment rubidium or caesium is used.

### Stepping and Slewing

There are two ways to correct an offset. A *step* sets the clock to a new value immediately, which
is visible to everything else on the system and can move time backwards. A *slew* instead runs the
clock slightly fast or slow until the offset is absorbed, so time stays monotonic but the correction
takes longer. By default we slew and perform steps only above `kalman.step_threshold`. Large steps
of the clock can be useful when an offset is large and waiting for smaller increments is undesirable
but can be disrupting to other processes and clients dependent on the system as they may be
expecting a smoother progression of time changes.

### Selection and Consensus

With several sources configured, the ones whose plausible ranges of true time overlap are
*selected*, and the rest disregarded — this is what protects against a single lying or broken
server. *Consensus* is the combined estimate from that selected set, and
`synchronisation.minimum_agreeing_sources` is how many must overlap before the clock is touched
at all.

### Kiss-o'-Death

A server can tell a client to slow down or go away. In NTPv4 this is a *Kiss-o'-Death* (KoD): a
response with stratum 0 and a four-character code in the reference ID. NTPv5 has no codes, but
instead uses a poll value of 127 to mean "stop" and stratum 0 to mean the server has no valid time.

- `DENY`, `RSTR`, or an NTPv5 poll of 127: the server is dropped and not polled again until
  belville restarts.
- `RATE`: the poll interval is raised one step, or to the server's advertised poll if that is
  longer, up to the maximum poll interval. That higher interval is a new minimum for the server
  and is never lowered again.
- Any other code, or an NTPv5 stratum of 0: the response is discarded and polling carries on.

If every configured NTP server has been dropped, belville exits with status 77.

### Hysteresis

Several parameters describe a decision that may be taken repeatedly, such as lengthening the poll
interval. *Hysteresis* is a count of how many times in a row the condition must hold before the
change is applied, so the value does not oscillate on noise.
