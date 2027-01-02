SHELL := /bin/bash

# Ignore rules (Ignore File Rules): no tracked file may match a .gitignore rule.
lint: lint-ignore
lint-ignore:
	@files="$$(git ls-files -ci --exclude-per-directory=.gitignore)"; \
	if [ -n "$$files" ]; then echo "Tracked but ignored (Ignore File Rules):"; echo "$$files"; exit 1; fi

# Build the package and run its tests against the recorded fixtures.
# The Command Line Tools' build system sometimes leaves Swift Testing's macro
# plugin out of the test compile ("plugin for module 'TestingMacros' not found").
# Naming the plugin folder of the swift that runs lets the compiler find it every time.
# Expanded only when the test target runs, so other targets need no toolchain.
testing_plugins = $(shell swift -print-target-info | sed -n 's/.*"runtimeResourcePath": "\(.*\)".*/\1/p')/host/plugins/testing
test: test-firmware
	$(if $(wildcard $(testing_plugins)),,$(error Swift Testing plugin folder not found: $(testing_plugins)))
	swift test -Xswiftc -plugin-path -Xswiftc "$(testing_plugins)"

# The mic firmware's logic and frame format, run with the Mac's Python 3 (no packages needed).
test-firmware:
	PYTHONDONTWRITEBYTECODE=1 PYTHONPATH=firmware python3 -m unittest discover -s firmware/tests

# Test, build and sign the app into dist/swift.
build:
	packaging/build-swift.sh

# Make the files of a release in dist/release; publishes nothing (docs/release-tinktone.md).
release:
	packaging/release.sh

.PHONY: lint lint-ignore test test-firmware build release
