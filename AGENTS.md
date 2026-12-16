# AGENTS.md

Before you change code, read @CONTRIBUTING.md and follow it, except for pull requests.

Run make lint and make test before you push.

## No pull requests

The maintainer and AI agents don't open pull requests. Work on a branch from the latest
`main`, then merge it yourself and push:

```sh
git switch main && git pull --ff-only
git merge --no-ff fix/missed-tones
git push origin main
git branch -d fix/missed-tones
```

Never force-push `main`. Where CONTRIBUTING.md says "pull request", read "the branch": docs,
the CHANGELOG line and any decision record go into its commits, and the merge is the decision.
Pull requests are only for outside contributors.
