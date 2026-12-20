# Releasing

One-time GitHub settings (required by .github/workflows/release.yml):
1. Settings → Environments → environment `release` with required reviewers
   (repo owner): every release run waits for manual approval.
2. Settings → Rules → Rulesets → tag ruleset for `v*` restricting tag
   creation to repo admins.
3. Releases are cut by pushing a `v*` tag pointing at a commit on `main`.
   The workflow refuses tags whose commit is not reachable from `main`.

Changes land on main via pull requests (squash merge). CI runs on every PR
and on main; the PR title becomes the release-notes line, so write it as a
user-facing change description.

Release checklist (one release per merged issue):
- [ ] PR merged, CI green on main
- [ ] `swift run -c release tokograph --measure` → 手元の全ログで、`load=1`のwallが3秒未満、`load=2`以降が2秒未満、peakRSSが200MB未満
- [ ] Manual: popover reopen re-triggers refresh
- [ ] Tag + push, approve the `release` environment run
- [ ] `gh attestation verify Tokograph.zip --repo moyashimegane/tokograph` on the published asset
- [ ] Release notes: auto-generated from PR titles; add a manual summary line if they are unclear
