# Build Workflow

This repository is built inside Docker on the host machine.

## Docker image

Build the image from the repository root:

```sh
cd /Users/igor404ik/Documents/pluto_sdr/plutosdr-fw
docker build --platform linux/amd64 -t plutosdr-fw-build:22.04 .
```

Recommended container launch:

```sh
cd /Users/igor404ik/Documents/pluto_sdr

docker run --rm -it \
  --platform linux/amd64 \
  -v "$PWD:/workspace" \
  -w /workspace/plutosdr-fw \
  plutosdr-fw-build:22.04 \
  sh
```

## XSA source of truth

The nano target reads the XSA from:

```text
hdl/projects/nano_sdr_pluto/nano_sdr_pluto.sdk/system_top.xsa
```

Copy a new XSA there before rebuilding firmware.

Check the XSA contents:

```sh
cd /workspace/plutosdr-fw
md5sum hdl/projects/nano_sdr_pluto/nano_sdr_pluto.sdk/system_top.xsa
unzip -l hdl/projects/nano_sdr_pluto/nano_sdr_pluto.sdk/system_top.xsa | sed -n '1,80p'
```

To avoid stale cached hardware artifacts, remove the copied XSA and bitstream in `build/` before rebuilding:

```sh
cd /workspace/plutosdr-fw
rm -f build/system_top.xsa build/system_top.bit build/nano_sdr_pluto.itb build/pluto.frm build/pluto.frm.md5
```

## Firmware build

Prepare a clean Linux source tree in container-local `/tmp`:

```sh
cd /workspace/plutosdr-fw
rm -rf /tmp/linux-src
mkdir -p /tmp/linux-src
git --git-dir="$(git -C linux rev-parse --git-dir)" --work-tree=/tmp/linux-src checkout -f HEAD -- .
```

Build the firmware artifacts:

```sh
cd /workspace/plutosdr-fw
PATH="/workspace/plutosdr-fw/buildroot/output/host/bin:/workspace/plutosdr-fw/buildroot/output/host/sbin:$PATH" \
make TARGET=nano_sdr_pluto LINUX_SRC_DIR=/tmp/linux-src SKIP_LEGAL=1 build/boot.frm build/pluto.frm
```

Main output files:

```text
build/boot.frm
build/pluto.frm
build/nano_sdr_pluto.itb
build/system_top.xsa
build/system_top.bit
```

Verify that the build used the intended XSA:

```sh
cd /workspace/plutosdr-fw
md5sum hdl/projects/nano_sdr_pluto/nano_sdr_pluto.sdk/system_top.xsa
md5sum build/system_top.xsa
```

The hashes must match.

## Userspace TX utility build

The custom TX test application is `main.c`.

Build it inside the same container with the Buildroot toolchain wrapper:

```sh
cd /workspace/plutosdr-fw

/tmp/plutosdr-buildroot-output/host/bin/arm-linux-gnueabihf-gcc \
  -O2 main.c \
  -I/tmp/plutosdr-buildroot-output/staging/usr/include \
  -L/tmp/plutosdr-buildroot-output/staging/usr/lib \
  -Wl,-rpath-link,/tmp/plutosdr-buildroot-output/staging/usr/lib \
  -liio \
  -o tx_app
```

Check the result:

```sh
file tx_app
ls -lh tx_app
```

## Deploy test utility to Pluto

Copy the binary and test packet to the board:

```sh
scp tx_app root@192.168.2.1:/tmp/
scp packet.bin root@192.168.2.1:/tmp/
```

Run it on the device:

```sh
ssh root@192.168.2.1
chmod +x /tmp/tx_app
/tmp/tx_app -f /tmp/packet.bin --tx-lo-hz 433920000 --tx-fs-hz 1000000 --tx-bw-hz 1000000 --tx-gain-db -10
```

## Notes

- Do not rely on `build/system_top.xsa` being refreshed automatically; remove it before rebuilds.
- Use the Buildroot compiler wrapper, not the distro `arm-linux-gnueabihf-gcc`, to avoid broken sysroot and libc lookup.
- Local build outputs like `tx_app`, `pluto.frm`, and scratch directories under `buildroot/` should not be treated as source files.