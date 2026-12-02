# Makefile for dwlb-status

SHELL := /bin/sh

PROG := dwlb-status
SRC  := dwlb-status.c
HN_FEED := dwlb-status-hacker-news

CC      ?= gcc
CFLAGS  ?= -O2 -pipe -Wall -Wextra -march=native
LDFLAGS ?=

# Install location: defaults to $HOME/.local/bin
PREFIX ?= $(HOME)/.local
BINDIR ?= $(PREFIX)/bin

.PHONY: all clean install uninstall test

all: $(PROG)

$(PROG): $(SRC)
	$(CC) $(CFLAGS) $(CPPFLAGS) $< -o $@ $(LDFLAGS)

test: $(PROG)
	python3 ../test/status-ticker.py
	@tmp=$$(mktemp); trap 'rm -f "$$tmp"' EXIT; \
		$(CC) $(CFLAGS) $(CPPFLAGS) ../test/status-battery.c -o "$$tmp" $(LDFLAGS) && "$$tmp"

install: $(PROG)
	@mkdir -p "$(BINDIR)"
	@install -m 0755 "$(PROG)" "$(BINDIR)/$(PROG)"
	@install -m 0755 "$(HN_FEED)" "$(BINDIR)/$(HN_FEED)"
	@echo "Installed $(PROG) to $(BINDIR)"

uninstall:
	@rm -f "$(BINDIR)/$(PROG)" "$(BINDIR)/$(HN_FEED)"
	@echo "Removed $(BINDIR)/$(PROG)"

clean:
	@rm -f "$(PROG)" *.o
