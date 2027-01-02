# Partial H.264 pictures on the ROCK 3A

The default receiver still submits complete pictures. For an explicit
Rockchip live experiment, set `QOPENHD_TEST_PARTIAL_AVC=1` before starting
the native receiver. This allows an already joined AVC refresh stream to
keep the complete prefix when a later slice loses RTP fragments within the
same timestamp. The marker must arrive. A torn FU is never submitted.
Partial pictures cannot start a decoder or establish a new refresh window.
HEVC, Pi, NXP and movie playback keep their previous behavior.

## Bench, 2 January 2027

Zero 3W IMX519 to ROCK 3A through OpenHD 2bbd496 and Wave 5172e3c,
manual 1080p60 H.264, 12 Mbit/s target, MCS2 HT40+, FEC 8+1.
[Station setup and earlier measurements](https://github.com/OpenHD-Technologies/OpenHD-Wave/tree/0e03683/docs/bench/2027-01-02/receiver).
Both native MPP probes ran concurrently on CPUs 1–3. One shared local
test relay took the OpenHD output on 5600 and forwarded identical RTP
packets to two loopback ports (5602 and 5603 in the two probe builds).
The probes ran for 82 and 46 seconds per pair, respectively. They used
the receiver from da54d9af and an experimental build with partial AVC
enabled before the opt-in switch was added. Neither used the UI.

The relay counted RTP markers starting at zero. It removed a middle
FU-A fragment of the second predictive slice when the marker count
modulo seven equalled three, or once at marker count 320. Losses on
the actual radio link were additional. In the logs the baseline
precedes the experiment. Counts cover each probe's own lifetime.
The marker count includes two more seconds of relay traffic.

| Additional losses | Decoder output before / after | Partial inputs | MPP damage flags before / after | Longest output gap before / after |
| --- | ---: | ---: | ---: | ---: |
| [625](burst.txt) | 3,546 / 4,135 | 589 | 0 / 4,069 | 494 / 354 ms |
| [1](single.txt) | 2,147 / 2,155 | 7 | 0 / 190 | 179 / 179 ms |

MPP can flag frames following a damaged reference. Visual corruption
was not measured. The single injected loss does not isolate a single
damaged picture because the live link lost other packets. These runs
do not establish when the damage flag clears. Keep this option disabled
in release images until recovery and presentation have been checked.
