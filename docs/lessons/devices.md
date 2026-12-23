# Lessons: the iPhone and the iPad: cores, thermal state, QoS, energy

Moved here as they were from AGENTS.md on 2026-12-23 (process 2). Each is one
finding of one module; the decision records in `docs/decisions/` hold the story.
A new lesson goes into the file of its area, and only when it would change what
the next person does.

 - Collector threads at low QoS land on the efficiency cores when workers
   are busy and run at a third to a half of their speed. Set their QoS
   deliberately; it decides whether the collector keeps up.
 - The iPhone runs this interpreter twice as fast as the M2 Max on one
   thread and slower across workers; four of its six cores are efficiency
   cores. Any collector or marker thread at utility QoS runs on them and
   can be 5x slower; on a phone QoS decides whether a cycle completes.
 - Device numbers carry a thermal state. The phone went from nominal to
   serious in 12 minutes of matrix and ran up to 15 percent slower; cooling
   took 7 minutes. Log `ProcessInfo.thermalState` on every result line,
   repeat the first kernel at the end, and compare only configurations run
   back to back.
 - A single latency-bound thread on an idle iPhone P cluster runs in one of
   two regimes from launch to launch, the slow one 2.5 to 4x per miss, for
   every representation. A thread that only spins on the other P core
   removes it. Before reading a single-thread device number, check the
   per-launch spread and whether the rest of the cluster was idle.
 - Default pthread attributes give workers QoS `default` on Darwin, not
   user-initiated. Log the QoS each thread actually got on every result
   line; the first three experiments' workers ran at `default`.
 - Energy on iOS: `ri_energy_nj` from `proc_pid_rusage` is the process's
   CPU energy; `ri_billed_energy` is work others did on its behalf and falls
   when the app gets busy. Per-thread and per-core-type energy comes from
   `proc_pidinfo(PROC_PIDTHREADCOUNTS)`, a private flavor that worked on
   iOS 27. Neither counts DRAM, display or the render server; say so.
 - Below about 50 MB/s of allocation the whole app, main thread included,
   runs on efficiency cores whatever QoS you ask for, and the collector's
   QoS changes energy by under 10 percent. QoS matters from 100 MB/s up;
   there the marker at utility costs a fifth of the energy per cycle and
   kept up, and the young collector at utility made the main thread wait.
   Mixed is the device policy: collector user-initiated, marker utility.
 - An empty Smalltalk turn on every 120 Hz frame costs nothing beyond the
   display link itself.
 - Device iteration is fast: about one second per launch over `devicectl`,
   with stdout streamed. Design device benchmarks as one kernel per launch
   so a crash costs one run and thermal state is logged per launch.
 - The marker is a stopper too, and at utility QoS twelve default-QoS busy
   loops starved one final mark to 20 s. A QoS policy for a thread has to
   cover every role it plays, the stopper role included. Module 7 settled
   it: a stopper outside the worker table is raised to user-initiated for
   its stop and restored afterwards, counted as `stopperQoSRaises`.
 - A path never exercised is a path never tested, even when its code
   is tested. 9d's remote session was measured Mac to Mac on the Mac's
   own address, so neither macOS Local Network privacy (every LAN host
   "No route to host" for the session's process tree) nor the two script
   bugs in the phone's path (a token copied onto a directory, the first
   address in the phone's list being the USB link's) showed until the
   first device run. A row that stands in for the device is a row that
   does not test the device's path; say so in the doc and run the real
   one as soon as the owner's part is done.
 - A thermal state is a label, not a clock. The iPad's performance
   cluster fell from 2.3 to 1.3 GHz under sustained load while the state
   read "fair", and its one-thread clock never fell at "serious". Log each
   thread's clock and IPC (cycles and instructions per CPU second from
   the per-thread counters) beside the thermal state.
 - An energy counter is checked against a known workload on each chip
   before two devices are compared (`mode=spin`: N threads for a fixed
   CPU time). The A12X reports less per cycle on a performance core than
   on its own efficiency core; that is a coefficient, not a measurement.
 - Over Wi-Fi the first request after an idle gap of a quarter second or
   more costs about a beacon interval (100 ms) on both devices: the radio
   dozes. A latency maximum over Wi-Fi is read beside the target's own
   time for the same request id (`requests-<tag>.txt`,
   `scripts/link-probe.sh`), or it says nothing about the target.
 - A QoS policy decided once per cycle cannot answer a resource that
   empties mid-cycle. The marker's raise was decided at the initial mark
   from old space alone; the entry table emptied while it swept. A policy
   is re-decided at every young collection while a cycle runs and watches
   every resource a fallback can exhaust, the same list as the trigger's.
 - A frame gap with no stop, no long turn and a free main thread may be
   the display's. The first idle row's 272 to 595 missed frames (five
   matrices, 2026-11-07 to 09) were the Mac mini's display turned off by
   powerd inside the window: the golden launches before it woke the
   display without holding it, so with the user idle powerd asked for an
   off at every exit, and one landed in the first scenario window though
   that launch held a display assertion from its link's start. Every
   measurement launch holds `PreventUserIdleDisplaySleep` from `main`;
   read `pmset -g log` beside any gap no stop explains, and the gap
   records (`gaps100`, `gap_max_at_ms`, `trace gap`) say where it sat.
   The matrix's warm-up launch is not a row.
 - A before and after on a device is run in both orders. The first pair
   ran the module's shell second, hotter, and it missed more frames; the
   second pair, the other way round, did not. The thermal state on each
   line said which block was hot but not what the block would have done
   cool.
 - A QoS override is worth what the process's ceiling lets it be. A
   command-line process on macOS runs user-initiated and user-interactive
   threads at priority 31, the priority of default-QoS busy loops; an
   app's user-initiated is 37. A raise that keeps the marker ahead of
   load in the shells does nothing in a test process or a headless host.
   Probe the priority a thread actually got before reasoning from its QoS.
 - A file's time is proof of order only until the file is edited. The
   rule's file was corrected after the device rows and its mtime moved
   past them. A rule written before the numbers is committed, or copied
   with its time, before the numbers are run.
 - A timer that is on time is paid for in wake-ups. The system joins
   `asyncAfter`'s timers: 200 Delays a second were 50 to 60 wake-ups a
   second and 4 ms late; on time they were 170 to 260 more. Lateness is
   priced in wake-ups, CPU and energy before it is called a fault.
 - A cost can be one machine's. A timer source for each Delay cost the
   Mac's and the iPhone's workers less CPU than `asyncAfter` and the
   iPad's a quarter more. "One form for all machines" in the rule and
   the oldest device in the rows are what decided.
 - A cost can be one core's, and so can an explanation. A jump through a
   table at the cold function's entry cost `st:closures` 1.34 of clang's
   on the iPhone 13 Pro and 1.06 on the iPad Pro at the same instructions
   (1.45 against 1.16 in cycles on the phone). The fix tried for it had
   read as "no help" on the Mac and on the iPad and took the phone's row to
   1.12. An explanation rejected on one machine is tried on the machine
   that showed the cost before it is dropped.
 - On the iPhone a higher instruction rate buys a slower clock. Native
   code ran `walk` at an IPC of 2.7 to 2.9 against the interpreter's 2.4
   and the performance core 5 to 8 percent slower, in both producers, at
   "nominal" too. An engine comparison on a device is read in cycles
   beside milliseconds, with the clock of each launch.
 - Lines from a device's console end in a carriage return. A reader that
   takes the last field of a line reads `native=none\r` as no match, and
   the first medians of this part said so of every row. Strip it where
   the device's output is read, and a field that every row must have and
   no row has is a failed read, not a value.
 - Every column of a table is read before its row is given a cause. For
   three modules `walk` on the iPhone was "the core's clock"; decision
   82's own table had native code at 1.18 to 1.24 of the interpreter's
   instructions there, and nobody read that column. A row slower in time
   is read in instructions, cycles and clock, each against the other arm.
 - More instructions in fewer cycles is one machine's trade. The entry
   on ran 13.6 percent more instructions in 3.3 percent fewer cycles on
   the Mac; the iPhone's clock fell when native code raised the
   instruction rate (decision 82). Such a gain is not carried to a
   device by argument.
