# TX DMA Runtime Status

## Current state

- Custom userspace TX utility lives in `main.c`.
- Test packet lives in `packet.bin`.
- The utility configures `ad9361-phy` through `libiio` and submits raw data directly to AXI DMAC through MMIO.
- The legacy IIO TX device path `cf-ad9361-dds-core-lpc` is no longer used.

## What is already verified

- `ad9361-phy` exists and accepts at least some runtime settings.
- AXI DMAC is present and readable at `0x7c420000`.
- Debug AXI-Lite blocks at `0x79030000` through `0x79080000` are readable.
- DMAC interface descriptor reports `src_type=0`, `dst_type=1`, `src_width=8`, `dst_width=8`.
- Userspace can allocate a DMA source buffer, resolve a physical address through `/proc/self/pagemap`, and write a transfer descriptor into DMAC registers.

## Current blocker

- DMAC transfer submit increments queued transfer IDs but does not complete.
- `TRANSFER_DONE` stays zero.
- `ACTIVE_TRANSFER_ID` stays zero.
- `CURRENT_SRC_ADDR` stays zero.
- This indicates the transfer is queued from software's perspective but the hardware data path does not actually begin moving samples.

## Likely causes

- The custom TX stream sink is not asserting ready.
- The custom TX path requires a separate enable/start register write outside AXI DMAC.
- The instantiated DMAC/data-path wiring differs from the assumptions used by the current MMIO submit sequence.

## Recommended next steps

1. Identify whether the custom TX path has an explicit enable/start register.
2. Add a small register poke path in `main.c` once the control register address is known.
3. Correlate `hw69_dbg_*` register changes with a known-good start sequence.
4. If needed, compare the submit sequence against the exact HDL-side DMAC integration and stream handshake expectations.

## Not included in this commit

- `tx_app` binary
- `pluto.frm`
- `.DS_Store`
- unrelated dirty submodule state in `hdl/` and `linux/`
- unrelated top-level edits in `Makefile` and `scripts/nano_sdr_pluto.mk`