
VIVADO_VERSION ?= 2023.2

# Use Buildroot External Linaro GCC 7.3-2018.05 arm-linux-gnueabihf Toolchain
CROSS_COMPILE = arm-linux-gnueabihf-
TOOLS_PATH = PATH="$(CURDIR)/buildroot/output/host/bin:$(CURDIR)/buildroot/output/host/sbin:$(PATH)"
TOOLCHAIN = $(CURDIR)/buildroot/output/host/bin/$(CROSS_COMPILE)gcc

NCORES = $(shell grep -c ^processor /proc/cpuinfo)
VIVADO_SETTINGS ?= /opt/Xilinx/Vivado/$(VIVADO_VERSION)/settings64.sh
VSUBDIRS = hdl buildroot linux u-boot-xlnx

VERSION=$(shell git describe --abbrev=4 --dirty --always --tags)
LATEST_TAG=$(shell git describe --abbrev=0 --tags)
UBOOT_VERSION=$(shell echo -n "PlutoSDR " && cd u-boot-xlnx && git describe --abbrev=0 --dirty --always --tags)
HAVE_VIVADO= $(shell bash -c "source $(VIVADO_SETTINGS) > /dev/null 2>&1 && vivado -version > /dev/null 2>&1 && echo 1 || echo 0")
XSA_URL ?= http://github.com/analogdevicesinc/plutosdr-fw/releases/download/${LATEST_TAG}/system_top.xsa

ifeq (1, ${HAVE_VIVADO})
	VIVADO_INSTALL= $(shell bash -c "source $(VIVADO_SETTINGS) > /dev/null 2>&1 && vivado -version | head -1 | awk '{print $2}'")
	ifeq (, $(findstring $(VIVADO_VERSION), $(VIVADO_INSTALL)))
$(warning *** This repository has only been tested with $(VIVADO_VERSION),)
$(warning *** and you have $(VIVADO_INSTALL))
$(warning *** Please 1] set the path to Vivado $(VIVADO_VERSION) OR)
$(warning ***        2] remove $(VIVADO_INSTALL) from the path OR)
$(error "      3] export VIVADO_VERSION=v20xx.x")
	endif
endif

TARGET ?= pluto
SUPPORTED_TARGETS:=pluto sidekiqz2 nano_sdr_pluto
LINUX_SRC_DIR ?= linux

# Include target specific constants
include scripts/$(TARGET).mk

FIRMWARE_BASENAME ?= $(TARGET)

ifeq ($(TARGET),nano_sdr_pluto)
UBOOT_BUILD_DIR ?= /tmp/plutosdr-fw-uboot-$(TARGET)
UBOOT_MAKE_O := O=$(UBOOT_BUILD_DIR)
UBOOT_ARTIFACT_DIR := $(UBOOT_BUILD_DIR)
LINUX_BUILD_DIR ?= /tmp/plutosdr-fw-linux-$(TARGET)
LINUX_MAKE_O := O=$(LINUX_BUILD_DIR)
LINUX_ARTIFACT_DIR := $(LINUX_BUILD_DIR)
else
UBOOT_ARTIFACT_DIR := u-boot-xlnx
LINUX_ARTIFACT_DIR := linux
endif

ifeq (, $(shell which dfu-suffix))
$(warning "No dfu-utils in PATH consider doing: sudo apt-get install dfu-util")
TARGETS = build/$(FIRMWARE_BASENAME).frm
ifeq ($(TARGET),nano_sdr_pluto)
TARGETS += build/boot.frm
endif
ifeq (1, ${HAVE_VIVADO})
TARGETS += build/boot.frm jtag-bootstrap
endif
else
TARGETS = build/$(FIRMWARE_BASENAME).dfu build/uboot-env.dfu build/$(FIRMWARE_BASENAME).frm
ifeq ($(TARGET),nano_sdr_pluto)
TARGETS += build/boot.dfu build/boot.frm
endif
ifeq (1, ${HAVE_VIVADO})
TARGETS += build/boot.dfu build/boot.frm jtag-bootstrap
endif
endif

ifeq ($(findstring $(TARGET),$(SUPPORTED_TARGETS)),)
all:
	@echo "Invalid `TARGET variable ; valid values are: $(SUPPORTED_TARGETS)" &&
	exit 1
else
all: clean-build $(TARGETS) zip-all legal-info
endif

.NOTPARALLEL: all

TARGET_DTS_FILES:=$(foreach dts,$(TARGET_DTS_FILES),build/$(dts))

TOOLCHAIN:
	make -C buildroot ARCH=arm zynq_$(TARGET)_defconfig
	make -C buildroot toolchain

build:
	mkdir -p $@

%: build/%
	cp $< $@


### u-boot ###

$(UBOOT_ARTIFACT_DIR)/u-boot $(UBOOT_ARTIFACT_DIR)/tools/mkimage: TOOLCHAIN
	$(TOOLS_PATH) make -C u-boot-xlnx $(UBOOT_MAKE_O) ARCH=arm CROSS_COMPILE=$(CROSS_COMPILE) zynq_$(TARGET)_defconfig
	$(TOOLS_PATH) make -C u-boot-xlnx $(UBOOT_MAKE_O) ARCH=arm CROSS_COMPILE=$(CROSS_COMPILE) UBOOTVERSION="$(UBOOT_VERSION)"

.PHONY: $(UBOOT_ARTIFACT_DIR)/u-boot

$(UBOOT_ARTIFACT_DIR)/u-boot.img $(UBOOT_ARTIFACT_DIR)/spl/boot.bin: $(UBOOT_ARTIFACT_DIR)/u-boot

build/u-boot.elf: $(UBOOT_ARTIFACT_DIR)/u-boot | build
	cp $< $@

build/uboot-env.txt: $(UBOOT_ARTIFACT_DIR)/u-boot | build
	$(TOOLS_PATH) CROSS_COMPILE=$(CROSS_COMPILE) UBOOT_BUILD_DIR=$(UBOOT_ARTIFACT_DIR) scripts/get_default_envs.sh > $@

build/uboot-env.bin: build/uboot-env.txt
	$(UBOOT_ARTIFACT_DIR)/tools/mkenvimage -s 0x20000 -o $@ $<

### Linux ###

$(LINUX_ARTIFACT_DIR)/arch/arm/boot/zImage: TOOLCHAIN
	$(TOOLS_PATH) make -C $(LINUX_SRC_DIR) $(LINUX_MAKE_O) ARCH=arm CROSS_COMPILE=$(CROSS_COMPILE) zynq_$(TARGET)_defconfig
	$(TOOLS_PATH) make -C $(LINUX_SRC_DIR) $(LINUX_MAKE_O) -j $(NCORES) ARCH=arm CROSS_COMPILE=$(CROSS_COMPILE) zImage UIMAGE_LOADADDR=0x8000


.PHONY: $(LINUX_ARTIFACT_DIR)/arch/arm/boot/zImage


build/zImage: $(LINUX_ARTIFACT_DIR)/arch/arm/boot/zImage | build
	cp $< $@

### Device Tree ###

$(LINUX_ARTIFACT_DIR)/arch/arm/boot/dts/%.dtb: TOOLCHAIN $(LINUX_SRC_DIR)/arch/arm/boot/dts/%.dts $(LINUX_SRC_DIR)/arch/arm/boot/dts/zynq-pluto-sdr.dtsi
	$(TOOLS_PATH) make -C $(LINUX_SRC_DIR) $(LINUX_MAKE_O) ARCH=arm CROSS_COMPILE=$(CROSS_COMPILE) zynq_$(TARGET)_defconfig
	$(TOOLS_PATH) DTC_FLAGS=-@ make -C $(LINUX_SRC_DIR) $(LINUX_MAKE_O) -j $(NCORES) ARCH=arm CROSS_COMPILE=$(CROSS_COMPILE) $(notdir $@)

build/%.dtb: $(LINUX_ARTIFACT_DIR)/arch/arm/boot/dts/%.dtb | build
	dtc -q -@ -I dtb -O dts $< | sed 's/axi {/amba {/g' | dtc -q -@ -I dts -O dtb -o $@

### Buildroot ###

buildroot/output/images/rootfs.cpio.gz:
	@echo device-fw $(VERSION)> $(CURDIR)/buildroot/board/$(TARGET)/VERSIONS
	@$(foreach dir,$(VSUBDIRS),echo $(dir) $(shell cd $(dir) && git describe --abbrev=4 --dirty --always --tags) >> $(CURDIR)/buildroot/board/$(TARGET)/VERSIONS;)
	make -C buildroot ARCH=arm zynq_$(TARGET)_defconfig

ifneq (1, ${SKIP_LEGAL})
	make -C buildroot legal-info
	scripts/legal_info_html.sh "$(COMPLETE_NAME)" "$(CURDIR)/buildroot/board/$(TARGET)/VERSIONS"
	cp build/LICENSE.html buildroot/board/$(TARGET)/msd/LICENSE.html
else
	printf '%s\n' '<html><body><pre>Legal information was skipped for this local build.</pre></body></html>' > buildroot/board/$(TARGET)/msd/LICENSE.html
endif

	make -C buildroot BUSYBOX_CONFIG_FILE=$(CURDIR)/buildroot/board/$(TARGET)/busybox-1.25.0.config all

.PHONY: buildroot/output/images/rootfs.cpio.gz

build/rootfs.cpio.gz: buildroot/output/images/rootfs.cpio.gz | build
	cp $< $@

build/$(TARGET).itb: $(UBOOT_ARTIFACT_DIR)/tools/mkimage build/zImage build/rootfs.cpio.gz $(TARGET_DTS_FILES) build/system_top.bit
	$(UBOOT_ARTIFACT_DIR)/tools/mkimage -f scripts/$(TARGET).its $@

build/system_top.xsa:  | build
ifeq (1, ${HAVE_VIVADO})
	bash -c "source $(VIVADO_SETTINGS) && make -C hdl/projects/$(TARGET) && cp hdl/projects/$(TARGET)/$(TARGET).sdk/system_top.xsa $@"
	unzip -l $@ | grep -q ps7_init || cp hdl/projects/$(TARGET)/$(TARGET).srcs/sources_1/bd/system/ip/system_sys_ps7_0/ps7_init* build/
else ifneq ($(XSA_FILE),)
	cp $(XSA_FILE) $@
else ifneq ($(XSA_URL),)
	wget -T 3 -t 1 -N --directory-prefix build $(XSA_URL)
endif

### TODO: Build system_top.xsa from src if dl fails ...

build/sdk/fsbl/Release/fsbl.elf build/system_top.bit : build/system_top.xsa
	rm -Rf build/sdk
ifeq (1, ${HAVE_VIVADO})
	bash -c "source $(VIVADO_SETTINGS) && xsct scripts/create_fsbl_project.tcl"
else
	unzip -p build/system_top.xsa '*.bit' > build/system_top.bit
endif

ifeq ($(TARGET),nano_sdr_pluto)
build/boot.bin: $(UBOOT_ARTIFACT_DIR)/spl/boot.bin $(UBOOT_ARTIFACT_DIR)/u-boot.img | build
	cp $(UBOOT_ARTIFACT_DIR)/spl/boot.bin $@
	truncate -s 262144 $@
	dd if=$(UBOOT_ARTIFACT_DIR)/u-boot.img of=$@ bs=1024 seek=256 conv=notrunc
else
build/boot.bin: build/sdk/fsbl/Release/fsbl.elf build/u-boot.elf
	@echo img:{[bootloader] $^ } > build/boot.bif
	bash -c "source $(VIVADO_SETTINGS) && bootgen -image build/boot.bif -w -o $@"
endif

### MSD update firmware file ###

build/$(FIRMWARE_BASENAME).frm: build/$(TARGET).itb
	md5sum $< | cut -d ' ' -f 1 > $@.md5
	cat $< $@.md5 > $@

build/boot.frm: build/boot.bin build/uboot-env.bin scripts/target_mtd_info.key
	cat $^ | tee $@ | md5sum | cut -d ' ' -f1 | tee -a $@

### DFU update firmware file ###

build/%.dfu: build/%.bin
	cp $< $<.tmp
	dfu-suffix -a $<.tmp -v $(DEVICE_VID) -p $(DEVICE_PID)
	mv $<.tmp $@

build/$(FIRMWARE_BASENAME).dfu: build/$(TARGET).itb
	cp $< $<.tmp
	dfu-suffix -a $<.tmp -v $(DEVICE_VID) -p $(DEVICE_PID)
	mv $<.tmp $@

clean-build:
	rm -f $(notdir $(wildcard build/*))
	rm -rf build/*

clean:
	make -C u-boot-xlnx clean
	make -C linux clean
	make -C buildroot clean
	make -C hdl clean
	rm -f $(notdir $(wildcard build/*))
	rm -rf build/*

zip-all: $(TARGETS)
	zip -j build/$(ZIP_ARCHIVE_PREFIX)-fw-$(VERSION).zip $^

dfu-$(TARGET): build/$(FIRMWARE_BASENAME).dfu
	dfu-util -D build/$(FIRMWARE_BASENAME).dfu -a firmware.dfu
	dfu-util -e

dfu-sf-uboot: build/boot.dfu build/uboot-env.dfu
	echo "Erasing u-boot be careful - Press Return to continue... " && read key  && \
		dfu-util -D build/boot.dfu -a boot.dfu && \
		dfu-util -D build/uboot-env.dfu -a uboot-env.dfu
	dfu-util -e

dfu-all: build/$(FIRMWARE_BASENAME).dfu build/boot.dfu build/uboot-env.dfu
	echo "Erasing u-boot be careful - Press Return to continue... " && read key && \
		dfu-util -D build/$(FIRMWARE_BASENAME).dfu -a firmware.dfu && \
		dfu-util -D build/boot.dfu -a boot.dfu  && \
		dfu-util -D build/uboot-env.dfu -a uboot-env.dfu
	dfu-util -e

dfu-ram: build/$(FIRMWARE_BASENAME).dfu
	sshpass -p analog ssh root@$(TARGET) '/usr/sbin/device_reboot ram;'
	sleep 7
	dfu-util -D build/$(FIRMWARE_BASENAME).dfu -a firmware.dfu
	dfu-util -e

jtag-bootstrap: build/u-boot.elf build/ps7_init.tcl build/system_top.bit scripts/run.tcl scripts/run-xsdb.tcl
	$(TOOLS_PATH) $(CROSS_COMPILE)strip build/u-boot.elf
	zip -j build/$(ZIP_ARCHIVE_PREFIX)-$@-$(VERSION).zip $^

sysroot: buildroot/output/images/rootfs.cpio.gz
	tar czfh build/sysroot-$(VERSION).tar.gz --hard-dereference --exclude=usr/share/man --exclude=dev --exclude=etc -C buildroot/output staging

legal-info: buildroot/output/images/rootfs.cpio.gz
ifneq (1, ${SKIP_LEGAL})
	tar czvf build/legal-info-$(VERSION).tar.gz -C buildroot/output legal-info
endif


git-update-all:
	git submodule update --recursive --remote

git-pull:
	git pull --recurse-submodules
