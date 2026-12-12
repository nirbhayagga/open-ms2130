# SPDX-License-Identifier: MIT
SDCC ?= sdcc
PYTHON ?= python3
MS213X_FLASH ?= ms213x_flash

# make BOARD=ms2131: build for the MS2131 (own directory, so both can be built side by side)
BOARD ?= ms2130
ifeq ($(BOARD),ms2131)
B = build-ms2131
BOARD_FLAGS = -DBOARD_MS2131
else
B = build
endif

CFLAGS = -mmcs51 --model-large --opt-code-size --nolospre --noinvariant --noinduction --nogcse --std-c99 -Isrc -I$(B) $(BOARD_FLAGS)
LDFLAGS = -mmcs51 --model-large --code-loc 0x0000 --code-size 0xFC00 --xram-loc 0x1000 --xram-size 0x1000

SRCS = src/main.c src/spi_flash.c src/dwc3.c src/uvc.c src/video.c src/audio.c src/nosig.c src/hdmirx.c src/settings.c src/edid.c src/usb_hid.c
ifeq ($(BOARD),ms2131)
SRCS += src/hdmitx.c src/codec.c
# The flash is full: let SDCC optimize these files more, as far as the internal RAM allows. Functions that
# would need too much of it have a "#pragma nogcse".
OPT_MORE = $(addprefix $(B)/,hdmirx.rel settings.rel edid.rel hdmitx.rel codec.rel)
$(OPT_MORE): CFLAGS := $(filter-out --nolospre --noinvariant --noinduction --nogcse,$(CFLAGS))
$(B)/usb_hid.rel $(B)/video.rel: CFLAGS := $(filter-out --noinduction --nogcse,$(CFLAGS))
$(B)/dwc3.rel: CFLAGS := $(filter-out --noinduction,$(CFLAGS))
$(B)/spi_flash.rel: CFLAGS := $(filter-out --nogcse,$(CFLAGS))
endif
RELS = $(patsubst src/%.c,$(B)/%.rel,$(SRCS))

all: $(B)/open_ms2130.bin

$(B):
	mkdir -p $(B)

# Git build ID (HID status page 11); only rewritten when it changes
$(B)/fw_version.h: FORCE | $(B)
	$(PYTHON) tools/gen_version.py $@

$(B)/usb_hid.rel: $(B)/fw_version.h

$(B)/%.rel: src/%.c src/ms2130_regs.h src/spi_flash.h src/dwc3.h src/uvc.h src/video.h src/audio.h src/nosig.h src/hdmirx.h src/settings.h src/edid.h src/usb_hid.h src/hdmitx.h src/codec.h | $(B)
	$(SDCC) $(CFLAGS) -c $< -o $@

$(B)/open_ms2130.ihx: $(RELS)
	$(SDCC) $(LDFLAGS) $(RELS) -o $@

$(B)/open_ms2130.bin: $(B)/open_ms2130.ihx tools/pack_fw.py
	$(PYTHON) tools/pack_fw.py $< $@
	$(PYTHON) tools/pack_fw.py --verify $@

verify: $(B)/open_ms2130.bin
	$(PYTHON) tools/pack_fw.py --verify $<

flash: $(B)/open_ms2130.bin
	$(MS213X_FLASH) -w $<

# Host-side telemetry CLI (needs libusb-1.0 development files)
ctl: $(B)/open-ms2130-ctl

$(B)/open-ms2130-ctl: tools/open_ms2130_ctl.c | $(B)
	$(CC) -O2 -Wall -Wextra $< -o $@ $$(pkg-config --cflags --libs libusb-1.0)

# Host-side test of the HDMI OUT hot-plug / EDID code with simulated registers
TEST_CC = $(CC) -O1 -g -Wall -Wextra -fsanitize=undefined -fsanitize-trap=all -D_FORTIFY_SOURCE=2 -D__xdata= -D__code= -DBOARD_MS2131 -Isrc
test: tests/hdmitx_test.c tests/codec_test.c src/hdmitx.c src/hdmitx.h src/codec.c src/codec.h | $(B)
	$(TEST_CC) tests/hdmitx_test.c -o $(B)/hdmitx_test
	$(TEST_CC) tests/codec_test.c -o $(B)/codec_test
	$(B)/hdmitx_test
	$(B)/codec_test

clean:
	rm -rf build build-ms2131

.PHONY: all verify flash ctl test clean FORCE
FORCE:
