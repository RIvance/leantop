# LeanTop

LeanTop is a live Linux system monitor written in Lean 4. The dashboard shows CPU activity across logical cores, RAM and swap usage, network throughput, storage activity, and a searchable process table. Select a process and press **Enter** to inspect it while the rest of the system keeps sampling.

![screenshot](assets/screenshot.png)

## Run

On Linux with Elan and a C compiler installed, start the monitor from the project directory.

```sh
lake exe leantop
```

Use a UTF-8 terminal for the charts. The dashboard adjusts to the window, switching to a compact summary in smaller terminals. A nonempty `NO_COLOR` disables the palette. Use `--color` or `--no-color` to choose explicitly.

```sh
lake exe leantop --sort memory --filter firefox
lake exe leantop --once --interval 500
```

Redirecting output or running without an interactive terminal also produces one plain-text snapshot. A snapshot takes two readings one sampling interval apart. Run `lake exe leantop --help` for the full command line.

## Keyboard

| Key | Action |
| --- | --- |
| ↑ / ↓ or j / k | Select a process |
| PgUp / PgDn, g / G | Move a page, or jump to the first / last process |
| Enter | Inspect the selected process |
| / | Filter by name, or enter a PID |
| Enter / Esc while filtering | Apply the filter / restore the previous filter |
| Ctrl-U while filtering | Erase the search text |
| s / r | Cycle CPU, RSS, PID, and name sorting / reverse the order |
| p | Expand or collapse the process table |
| Space | Pause or resume sampling |
| + / - | Shorten or lengthen the sampling interval |
| ? / Esc | Show help / go back or clear a filter |
| q | Quit |

## Reading the dashboard

- **CPU** reports busy time across all logical CPUs. Core bars share the scale printed beneath them. When several cores share a column, the bar shows the busiest one. The adjacent history tracks overall CPU usage on a 0–100% scale.
- **Memory** uses the kernel's estimate of available RAM to calculate used memory. RSS in the process table is resident memory.
- **Network** combines receive and transmit counters for non-loopback interfaces. Each throughput graph scales to its visible peak. Virtual interfaces are included, so a packet traversing multiple interfaces can contribute more than once.
- **Storage** shows space used on the root filesystem. Read and write speeds cover whole block devices with a backing device in sysfs, across all mounts.
- **Processes** use one logical CPU as 100%, so multithreaded work can exceed 100%. Selection follows the PID and its kernel start time across refreshes. A dash marks an unavailable measurement, including the first interval for a new process or a reset counter.

The monitor reads the Linux procfs and sysfs visible to the process. In containers, the PID list and system counters can reflect different namespaces. Sampling and rendering run in Lean. A small native binding supplies terminal control, filesystem capacity, character widths, and kernel accounting units.

## Test

Run `lake test` with Python 3 available. It checks counter arithmetic, procfs parsing, process identity, display bounds, CLI behavior, and keyboard interaction in a real pseudoterminal, including terminal restoration after interrupt and suspend.
