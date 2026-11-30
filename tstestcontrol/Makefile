# Copyright (c) Tailscale Inc & AUTHORS
# SPDX-License-Identifier: BSD-3-Clause

.PHONY: all clean

all: libtstestcontrol.a

libtstestcontrol.a: ../go.mod ../go.sum tstestcontrol.go tstestcontrol.c tstestcontrol.h
	go build -buildmode=c-archive -o $@

clean:
	rm -f libtstestcontrol.a
