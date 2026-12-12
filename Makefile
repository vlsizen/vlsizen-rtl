# VLSIZEN RTL - run from the repo root
#   make sim / waves / lint / clean   -> APB (default topic)
#   make <target> TOPIC=amba/apb      -> pick a topic folder

TOPIC ?= amba/apb

.PHONY: all sim waves lint clean help

all sim waves lint clean:
	$(MAKE) -C $(TOPIC) $@

help:
	@echo "make sim | waves | lint | clean   [TOPIC=amba/apb]"
