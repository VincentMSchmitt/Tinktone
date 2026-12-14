# Ignore rules (Ignore File Rules): no tracked file may match a .gitignore rule.
lint: lint-ignore
lint-ignore:
	@files="$$(git ls-files -ci --exclude-per-directory=.gitignore)"; \
	if [ -n "$$files" ]; then echo "Tracked but ignored (Ignore File Rules):"; echo "$$files"; exit 1; fi

.PHONY: lint lint-ignore
