# Development: make test | lint | format | doc | check (everything before a release)
NVIM ?= nvim
VIMRUNTIME_DIR := $(shell $(NVIM) --clean --headless -c 'lua io.stdout:write(vim.env.VIMRUNTIME)' -c q 2>/dev/null)

test:
	scripts/test.sh all

test-headless:
	scripts/test.sh headless

test-pty:
	scripts/test.sh pty

lint:
	VIMRUNTIME=$(VIMRUNTIME_DIR) lua-language-server --check . --checklevel=Warning

format:
	stylua lua colors scripts tests

format-check:
	stylua --check lua colors scripts tests

doc:
	$(NVIM) --headless -u NONE -l scripts/gen_doc.lua

check: format-check lint doc test

.PHONY: test test-headless test-pty lint format format-check doc check
