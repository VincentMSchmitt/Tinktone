SHELL := /bin/bash

# Ignore rules (Ignore File Rules): no tracked file may match a .gitignore rule.
lint: lint-ignore
lint-ignore:
	@files="$$(git ls-files -ci --exclude-per-directory=.gitignore)"; \
	if [ -n "$$files" ]; then echo "Tracked but ignored (Ignore File Rules):"; echo "$$files"; exit 1; fi

# Compile and run the Swift tests against the recorded fixtures.
test:
	@mkdir -p build
	swiftc Native/{Signal,Capture,Output,Shortcut,InputGain,Feedback}.swift NativeTests/main.swift -o build/native-test
	build/native-test

# Test, build and sign the app into dist/swift.
build:
	packaging/build-swift.sh

.PHONY: lint lint-ignore test build
