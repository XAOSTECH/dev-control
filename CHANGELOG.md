# Changelog

## [0.5.25] - 2026-12-23 (re-release)

### Added
- add history scope to replace workflow
- add history-wide text replacement
- add CI issues PR and stars badges

### Fixed
- verify fallback script modules
- apply ShellCheck and shfmt remediation
- preserve external action updates
- reject repository-owned bumps
- ignore repository-owned actions
- revalidate labelled PRs
- remove duplicate maintenance gate
- run final consolidated codeql

### Changed
- chore: humanise hard-wrapped comments and prose

## [0.5.24] - 2026-12-17 (re-release)

### Added
- order and group commit notes (including rereleases)
- group duplicate commit notes
- add standalone commit-message cleaning
- add clean commit message mode
- route xaos-bot issue assignments

### Fixed
- refresh changelog and defer codeql
- sync pinned action dependencies
- apply ShellCheck and shfmt remediation
- preserve submodule and stash state
- preserve identifiers and maintenance failures
- retry origin synchronisation before rewrites
- simplify commit message cleaner CLI
- clean duplicate commit messages
- harden release and provenance automation
- use native token for label automation

### Changed
- chore: humanise hard-wrapped comments and prose
- refactor(release): remove re-release labels
- chore(workflows): update source-resolved action dependencies
- chore(template-loading): modify filestate
- chore: convert American spellings to British English

## [0.5.23] - 2026-12-12

### Added
- revalidate failed open PR checks
- add deterministic source remediations
- gate superseded committer provenance
- deduplicate security issues and PRs
- document and test Copilot remediation
- route unresolved findings to Copilot
- trust Copilot remediation pull requests
- add per-alert Copilot remediation
- add SC2144 remediation

### Fixed
- split oversized remediation block
- normalise retried PR metadata
- retry transient GitHub API failures
- handle terminal conclusions as completed
- bundle rule-family remediations
- retry stale Copilot autofixes
- retry failed merges and use merge fallback
- account for C# CodeQL notes
- reconcile stale bundles and merge gates
- scan only changed languages
- restore pull request validation trigger
- run bot validation in base context
- never reopen closed bundles
- use normal PR automerge path
- fix codeql security regressions
- reduce inactive security fan-out
- trust security app bot
- chain closed bundle jq filters
- bundle fixes and wait for automerge
- fix reconciliation JSON fallbacks
- validate reconciliation JSON arrays
- split oversized remediation run block
- distinguish identity override logs
- apply ShellCheck, shfmt and CodeQL remediation
- preserve superseded committers as coauthors
- reattribute bot commits for host signing
- canonicalise commit provenance trailers
- allow host key fallback for bot commits
- sign commits with matching identities
- preserve identity and restore backup refs
- add alert and issue provenance
- stop repeated merge attempts
- replace aggregate issues with remaining issue
- reconcile append-only alert issues
- sign cleaned Copilot commits
- merge rewritten Copilot branch SHA
- resolve dc-init conflicts with latest base
- drop duplicate dc-init commits before rewrite
- drop empty Copilot commits and label early
- dispatch ready Copilot PRs with clean history
- retain selected template targets before stash
- prepare before installing templates
- use app write and aggregate fallbacks
- restore discovery and unavailable remote guards
- prioritise live owners in batch flows
- classify and stream remote label guards
- guard batch only-tags repos
- use live remote in only-tags
- guard only-tags by live owner
- avoid recursive submodule checkout
- verify dc-init stash creation
- prevent dc-init empty commits
- assign code alerts to Copilot
- consolidate deterministic remediation
- delegate repairs to auto-remediate
- unify hardcoded and Copilot remediation
- install latest shfmt release
- keep findings advisory

### Changed
- chore: humanise hard-wrapped comments and prose chore: humanise hard-wrapped comments and prose
- refactor(template-loading): extract and apply ownerguard

## [0.5.22] - 2026-12-09

### Changed
- refactor(release): centralise cumulative version planning

## [0.5.21] - 2026-12-09

### Added
- resolve action dependencies from source
- adapt direct REST signing workflows + mirror standalone sign-artifacts
- extract reusable selector match from --exclude + add --only nest filter
- install Ultralytics in the base image

### Fixed
- apply ShellCheck, shfmt and CodeQL remediation
- support inclusive SHA signing ranges
- detect broken HEAD graph gaps
- quarantine broken refs before repair
- repair corrupt object databases safely
- repair corrupt git object databases
- verify git backup object integrity
- clean duplicate and stale pull requests
- avoid duplicate workflow trailers
- use pull request trigger
- route action updates through pull requests
- sync and patch workflow templates
- automerge every dependabot bump
- detect languages through repository API
- ignore submodule gitlinks in language detect
- update stale issue and apply shellcheck diffs reliably
- require C source files for c-cpp detection
- use build-mode none for c-cpp
- skip built-in copilot chat extension
- move temporary storage to disk volumes
- fix exclude selector matching
- standardise automated commit subjects
- keep MCP config exception scoped
- update MCP configuration formats
- update terminal title during nest builds

### Changed
- chore: humanise hard-wrapped comments and prose
- test(fix-history): regenerate corrupt git fixtures
- chore(workflows): update source-resolved action dependencies
- refactor(workflows): consistently separate workflow headers

## [0.5.20] - 2026-12-07

### Added
- add nest priority flag
- share host AGNT scripts across containers

### Fixed
- apply ShellCheck, shfmt and CodeQL remediation
- refine nest priority matching and category order
- run AGNT bootstrap with root permissions
- reconcile setup after every dc-init
- reformat generated commit scopes
- detect C and C++ only with build evidence
- reconcile advanced CodeQL setup
- stage generated Dependabot config
- pin AGNT source instead of local dev-agent image

### Changed
- chore: humanise hard-wrapped comments and prose

## [0.5.19] - 2026-12-06 (re-release)

### Added
- add workflow-run URLs and PR/run trailers to its commits
- add working-tree reconcile flow for dc fix --reconcile
- reveal resolved module URLs and .gitmodules diff in dry-run
- plug agent files into shared footer

### Fixed
- pass workflow run URL through environment
- remove fixed API delay and fix code injection
- wait for maintenance patches before release
- remove forced JavaScript Node24 override
- refresh main after security gate
- wait for CodeQL API ingestion on dispatch
- gate releases and updates on security scans
- keep PR label inside gh command
- apply ShellCheck, shfmt and CodeQL remediation
- guard automerge by PR author
- make bot guards repository-agnostic
- align legacy bot identity with repoVars
- rebase automated PRs without merge commits
- remove duplicate dependency commit scopes
- sync action versions bidirectionally
- format workflow expressions and enable manual template sync
- attribute sync-templates commit to signed bot identity

### Changed
- chore: humanise hard-wrapped comments and prose

## [0.5.18] - 2026-11-30

### Added
- bump YOLO nano model v11n→v26n in streaming container template
- improve installation + bridge TensorRT and ONNX - remove redundant ffmpeg headers and export compiled headers - improve ONNX version filter - add core runtime libraries to bridge TensorRT and ONNX

### Fixed
- fetch latest libnvinfer packages in streaming container template
- bump libnvinfer packages in streaming container template
- switch back to microsoft onnxruntime via nuget packages in streaming container template
- switch from microsoft to intel onnxruntime in streaming container template
- remove huggingface-hub from data-science container template
- resolve CUDA runtime compatibility via repo-driven version matching
- accept --exclude and --exclude=values

### Changed
- chore(templates): sync action versions from .github/workflows
- chore(deps)(deps): bump XAOSTECH/dev-control/.github/actions/identity

## [0.5.17] - 2026-11-23 (re-release)

### Added
- resolve latest CUDA and bump Ubuntu version
- add fullscan resume capabilites
- fix fullscan errors + refactor

### Fixed
- resolve CUDA build break on Ubuntu 26.04
- skip push-triggered scan on PR merge commits
- exclude all concurrent runs of same workflow on same SHA
- apply ShellCheck, shfmt and CodeQL remediation

### Changed
- chore(templates): sync action versions from .github/workflows
- chore(deps)(deps): bump XAOSTECH/dev-control/.github/actions/identity
- chore: humanise hard-wrapped comments and prose

## [0.5.16] - 2026-11-13

### Added
- reflow prose inside show_help heredoc blocks
- bake core.editor=nano into every container git config
- suppress CI notifications for non-failure runs
- add sync-templates job to keep workflows-templates in sync
- gate automerge on all sibling CI checks passing
- friendlier --update UX for single-repo and glob-expansion cases

### Fixed
- trim whitespace from MEMBERS entries after comma-split
- exclude own check runs by suite ID instead of name
- skip git init for --batch and --update modes
- handle CheckSuite notification type alongside WorkflowRun
- use github user token instead of machine user token
- wait for notification creation, switch to workflow-id matching
- always run job and self-dismiss previous suppress-notifications runs
- add --shell=bash and shebang auto-fix
- correct sed backslash escaping for angle brackets
- escape angle brackets in commit subjects for markdown
- always overwrite CHANGELOG on re-release regardless of date
- fix initial release coverage and conditional install.sh
- surface errors in job log and use correct annotation severity
- only trigger on changes to .github/static/**
- skip gracefully when GitHub Pages is not enabled
- use placeholder bracket notation for secrets
- read glob-fallback prompt from /dev/tty to preserve stdin
- correct stray extra brace in BOT_CLIENT_ID_SECRET expression
- handle single-line <p> and blank accumulation in badge state machine
- read LICENCE_TYPE (British) first in badge generation
- preserve non-badge <p> blocks (icons) and body in readme_insert_badges
- --update without --batch now updates the current repo
- add dependabot/ branches to --only-cleanup sweep
- close artifact-poisoning alert, harden duplicate-issue guard
- push remote backup tag after sign/full-fix to survive /tmp reboot
- honour LICENCE_TYPE from repoVars.env by normalising American spelling

### Changed
- chore(templates): sync action versions from .github/workflows
- refactor(dc-fix): centralise all backup logic through lib/git/backup.sh

## [0.5.15] - 2026-11-11 (re-release)

### Added
- add --batch --only-cleanup and fix batch operation docs
- add --tags flag to create missing GitHub labels per repo
- add fix job to backfill notes for past releases
- add template loading test suite
- trigger prose and security maintenance workflows from weekly run
- add static pages and bats test runner templates
- auto-label minor/patch PRs for automerge and approve
- add Dependabot config and AI-powered auto-remediate workflow with ShellCheck patching, CodeQL fixes, and GitHub Models hints
- fall back to v0.1.0 when no prior releases exist

### Fixed
- read asset SHAs from GitHub API digest instead of downloading
- fix awk regression that dropped What's Changed and Installation sections
- sanitise version input against common typos before validation
- compute complete checksums for all assets on every release
- extend --only-cleanup to cover workflow branches and prune stale ones in-workflow
- skip tests gracefully when no suite exists, guard against duplicate PRs
- fix predecessor tag direction and include .sha256 sidecar in checksums
- fix 404 log URL and bash syntax error in fix job
- honour --exclude for multi-level relative paths at any depth
- generate full release notes for all trigger types
- fallback BOT_CLIENT_ID_SECRET to BOT_APP_ID_SECRET for legacy config
- update stale action pins and parametrise hardcoded bot identity
- use env vars for step outputs, remove backtick injection, create missing label
- apply ShellCheck, shfmt and CodeQL remediation
- apply automated ShellCheck and CodeQL remediation
- fix stale CodeQL trigger
- state-machine awk that skips old badge block after H1 and removes duplicate badge blocks
- replace existing first badge block on 1AX instead of skipping; bail early when content unchanged
- add BOT_CLIENT_ID_SECRET and SECURITY_CLIENT_ID_SECRET substitutions to process_template
- use exact token match + remove extra suffix check that caused fallthrough to revoke selection 1AX functioning as A
- pass run_ids and notes_file through env to close artifact poisoning script injection
- generate image-based devcontainer in --base mode so VS Code never re-runs the Dockerfile

### Changed
- refactor(release): remove fix_release_version input and reuse version for both flows
- chore: consolidate releases — absorb changes into v0.5.15
- chore: humanise hard-wrapped comments and prose
- chore(docs): anglicise README footer licence link title
- chore(template-loading): anglicise global var LICENCE_TYPE
- chore(template-loading): americanise README template header licence shield href + footer URL
- Potential fix for code scanning alert no. 55: Artifact poisoning
- refactor(auto-remediate): coordination gate + shfmt + richer AI context
- chore(deps)(deps): bump actions/checkout from 6 to 7
- chore(deps)(deps): bump dotenv from 16.6.1 to 18.0.9 in /github-app
- chore(deps)(deps): bump actions/upload-pages-artifact from 3 to 5
- chore(deps)(deps): bump actions/deploy-pages from 4 to 5
- chore(deps)(deps): bump actions/github-script from 6 to 9
- chore(deps)(deps): bump actions/configure-pages from 5 to 6
- chore(deps)(deps-dev): bump @types/node in /github-app
- chore(deps)(deps): bump octokit from 4.1.4 to 5.0.5 in /github-app
- chore(deps)(deps-dev): bump typescript in /github-app
- docs(scripts): adapt --help

## [0.5.14] - 2026-11-09 (re-release)

### Added
- gum-powered traversable menus via tui.sh with numbered fallback
- add themed tui.sh launcher menu and render --help with real escapes
- group chore families, aggregate squashed messages, pin release tags
- add systemd user timer for weekly auto-updates; uninstall cleans up timer units
- add chmod+install.sh to release notes install snippets — tarball unpack alone was incomplete
- default to /opt/dev-control, detect unpacked-folder mode, offer source/tarball cleanup after install

### Fixed
- harden against artifact poisoning (alert no. 54)
- static licence shield with -- encoding and single-line header anchors
- re-clamp depth after dedup so the sign step is not skipped
- pass findings to summary job via artifact
- anglicise analyse - not a reserved actions keyword
- rename to 'CodeQL' - dashboard correlates results by exact workflow name, 'CodeQL Advanced Security' created a phantom stale entry
- add push trigger for dashboard visibility, ubuntu-26.04, explicit TypeScript scan of github-app/, Mon/Wed/Fri schedule
- static licence badge - shields.io github/license endpoint 404s when GitHub API doesn't detect licence; use badge/ with double-dash encoding instead

### Changed
- Potential fix for code scanning alert no. 55: Artifact poisoning
- Potential fix for code scanning alert no. 54: Artifact poisoning
- ci(workflows): migrate create-github-app-token app-id input to client-id
- chore: humanise hard-wrapped comments and prose
- ci(codeql): auto-detect languages into a per-language build-mode matrix with actions scanning and advanced queries
- ci(workflows): bump actions to node24 majors (app-token v3, artifacts v7/v8, checkout v6) and silence git branch/detached-HEAD warnings
- test(dedup): cover chore-family combine and CHANGELOG pinning

## [0.5.14] - 2026-11-02 (re-release)

### Added
- gum-powered traversable menus via tui.sh with numbered fallback
- add themed tui.sh launcher menu and render --help with real escapes
- group chore families, aggregate squashed messages, pin release tags
- add systemd user timer for weekly auto-updates; uninstall cleans up timer units
- add chmod+install.sh to release notes install snippets — tarball unpack alone was incomplete
- default to /opt/dev-control, detect unpacked-folder mode, offer source/tarball cleanup after install

### Fixed
- harden against artifact poisoning (alert no. 54)
- static licence shield with -- encoding and single-line header anchors
- re-clamp depth after dedup so the sign step is not skipped
- pass findings to summary job via artifact
- anglicise analyse - not a reserved actions keyword
- rename to 'CodeQL' - dashboard correlates results by exact workflow name, 'CodeQL Advanced Security' created a phantom stale entry
- add push trigger for dashboard visibility, ubuntu-26.04, explicit TypeScript scan of github-app/, Mon/Wed/Fri schedule
- static licence badge - shields.io github/license endpoint 404s when GitHub API doesn't detect licence; use badge/ with double-dash encoding instead

### Changed
- chore: humanise hard-wrapped comments and prose
- ci(codeql): auto-detect languages into a per-language build-mode matrix with actions scanning and advanced queries
- ci(workflows): bump actions to node24 majors (app-token v3, artifacts v7/v8, checkout v6) and silence git branch/detached-HEAD warnings
- test(dedup): cover chore-family combine and CHANGELOG pinning

## [0.5.14] - 2026-10-26

### Added
- add systemd user timer for weekly auto-updates; uninstall cleans up timer units
- add chmod+install.sh to release notes install snippets — tarball unpack alone was incomplete
- default to /opt/dev-control, detect unpacked-folder mode, offer source/tarball cleanup after install

### Fixed
- anglicise analyse - not a reserved actions keyword
- rename to 'CodeQL' - dashboard correlates results by exact workflow name, 'CodeQL Advanced Security' created a phantom stale entry
- add push trigger for dashboard visibility, ubuntu-26.04, explicit TypeScript scan of github-app/, Mon/Wed/Fri schedule
- static licence badge - shields.io github/license endpoint 404s when GitHub API doesn't detect licence; use badge/ with double-dash encoding instead

## [0.5.13] - 2026-10-19

### Added
- _reanchor_after_sign with date-check — skips squash-dropped tags, re-anchors sign-only orphans
- re-anchor release tags after full-fix rewrite
- restore diagnostics — orphaned tag detection, fix_orphaned_tags, --diagnose [--fix] [--batch]
- batch restore tracker — dc-fix --batch-restore <tracker>
- --offline/--online (default), conservative dedup in full-fix (chore only)

### Fixed
- re-anchor when all orphans resolvable, restore only when not; fix stale lease push
- remove reanchor from full-fix, add repo scan cache with --refresh-cache
- reanchor_release_tags set -e traps — use if/then and || true
- reset PRESERVE_TOPOLOGY and SIGNATURES_ALREADY_APPLIED between batch repos
- lost commits are informational only, only orphaned tags are issues
- replace tag re-anchoring with backup restore in diagnose --fix
- suppress '(fixes applied)' note on --dry-run
- correct $(fix:+ ...) expansion, add --offline/--online to diagnose_batch
- diagnose_batch fallback loop was missing _repo_filter call
- diagnose_batch falls back to remote backup tag scan when no tracker
- tracker_latest skips empty files, BATCH_DIR stamped, diagnose_batch cds to batch root
- persistent tracker in DEV_CONTROL_DIR/var, fetch remote backup tags for diagnosis
- exclude CHANGELOG commits from conservative squash — they anchor release tags
- push after direct-rebase sign, nest-mode dedup with conservative guard, DEDUP_TIMES=5 in full-fix
- skip archived repos in batch — read-only, signing cannot be pushed
- auto-confirm branch override prompt when ASSUME_YES
- rebase failures return 1 not exit 1, exclude test-repo from batch
- IFS corruption fix, auto-select topology option 2 in batch
- prevent set -e exit on stash failure — use if ! pattern
- pre-stash with failure-skip, pop after ops, double-stash guard, first-parent depth, -y warning prompt
- box rendering, origin/HEAD push, malformed date skip, batch noise
- owner guard from MEMBERS, --range respected, correct depth clamp, skip detached HEAD
- arithmetic 0
0 bug, depth clamping for shallow repos, --allow-empty in date restore
- ASSUME_YES unblocks cleanup in batch - auto-stash and skip interactive cleanup
- ASSUME_YES propagates to push/replace prompts; single batch warning before loop
- --allow-empty on rebase amend, skip sign when already signed, fix rollback branch name
- add --batch to --full-fix — iterates every sub-repo under cwd

### Changed
- chore: humanise hard-wrapped comments and prose
- refactor(dc-fix): _repo_filter shared function, diagnose_batch applies same owner/skip rules
- chore(gitignore): add var + improve dist
- refactor(dc-fix): unify --batch-restore with --restore --batch, remove BATCH_RESTORE_MODE
- chore(README): americanise
- chore: file mods

## [0.5.12] - 2026-09-21

### Fixed
- include self
- adapt + revalidate licence

### Changed
- chore: humanise hard-wrapped comments and prose
- chore: convert American spellings to British English

## [0.5.11] - 2026-08-03

### Fixed
- drop --global from git identity fallback in load_container_config
- fall back to host git identity in load_container_config
- suppress podman advisory on host; feat: add --nest category filter
- suppress podman Docker CLI advisory
- skip empty values in parse_container_yaml

### Changed
- docs(README): note --nest category filter and git identity config inheritance
- chore(alias-loading): add system aliases (fullscan clamav scan, showtime GSK renderer)

## [0.5.10] - 2026-07-06 (re-release)

### Added
- add --prune mode with graceful state awareness to protect excluded projects during global prune
- scaffold Dev-Control GitHub App; feat(fix-history): --drop accepts multiple commits
- add --combine to fuse two adjacent commits with preserved dates and signing
- add deduplication by squash
- expand BATS coverage with git utilities, plugin discovery and JSON validation

### Fixed
- correct ONNX Runtime download URL
- pass --pull=true to podman build to match VS Code defaults and avoid cache miss
- skip per-build wrapper prune when NESTED to prevent devcontainer cache miss
- regenerate root scaffold via dev-tools img on --nest . so postCreate runs
- --exclude matches bare folder names and no longer strips entries from nest.json
- prune wrappers once preliminarily for nest, skip per-build prune when NESTED
- drop --force from per-build wrapper prune so Podman skips in-use containers
- add git config to barebones (e.g. root) container
- auto-yes flag, dotted-label inspect, and exclude across all removal paths
- complete dc.bats suite and migrate residual gc_* identifiers
- scope per-project volumes by project slug

### Changed
- Merge pull request #99 from XAOSTECH/copilot/fix-container-startup-issues
- docs(changelog): record containerise cache fixes and new prune mode
- chore: update git tree visualisation
- chore(logs): actualise NTFS-compatibility log
- chore: update CHANGELOG for v0.5.10
- refactor(lib/git): dual-mode source/execute bootstrap
- chore(contain-streaming): patch libpcre3-dev to libpcre2-dev
- docs(log): index NTFS-related issues + refine 1.13-dev framing
- docs(log): introduce log/ with fuse-overlayfs/NTFS compatibility notes

## [Unreleased]

### Added
- `dc-fix --dedu xN` nest check: an optional multiplier (e.g. `x2`) that also resolves non-adjacent "abba abba" duplicates by collapsing every occurrence of a subject onto its last one, looping up to N rounds with fixpoint early-stop and verifying the net working tree is byte-identical (restoring on any mismatch). Bare `--dedu` stays consecutive-only. Adds a `--harness-dedu <range>` safe wrapper and BATS coverage.
- `dc-contain --prune` mode with graceful state awareness to prune containers/images while protecting excluded projects by temporarily starting them.
- `humanise.yml`: new self-contained workflow (template + active mirror) that reflows editor/AI hard-wrapped comments and prose paragraphs onto single logical lines and opens a pull request; bullets, headings, tables, code blocks, SPDX headers, shebangs and deliberate short lines are preserved.

### Changed
- `dc-init`: extract README/docs generation into `scripts/lib/readme.sh` with dynamic placeholder discovery — a template can be extended with new `{{TOKEN}}` placeholders and each resolves from a same-named variable, a git-config cache, an interactive prompt (skipped with `--defaults`) or empty, so generated docs carry no leftover literal placeholders.
- `dc-init`: slim the generated README template from ~250 to ~80 lines, remove promotional filler and the unbacked example/roadmap/support scaffolding, and rely on resolvable placeholders so a generated README is complete out of the box.
- `docs(README)`: slim and de-hype the project README — a succinct, neutral abstract, a compact command table with per-command examples collapsed behind a disclosure, and removal of promotional filler; the header badges and tree-viz embed are unchanged.
- `tree-viz`: collapse long non-branching (linear) runs into single "N commits" nodes for the static SVG so large or linear histories no longer stretch the image; merges, forks and tagged commits are always kept, the threshold scales with history length, small repos are left untouched, and the interactive HTML keeps full detail.
- `tree-viz`: redesign the README mini-SVG as a fixed-height horizontal banner (bounded width, clamped lanes, colour-coded nodes, collapsed runs as diamonds, tag/merge/fork accents) so it stays within a reasonable frame for any history size, and render collapsed runs as labelled diamonds in the full SVG.

### Fixed
- `dc-contain`: Fix 1/33 devcontainer cache miss by passing `--pull=true` to podman build, matching VS Code DevContainers default behaviour.
- `dc-contain`: Fix cache invalidation by skipping per-build wrapper prune when `NESTED=true` during `--nest`.
- `tree-viz`: derive the JSON and SVG `generated` timestamp from the HEAD committer date instead of wall-clock time, so unchanged history no longer produces an endless stream of spurious "update git tree visualisation" commits.
- `tree-viz`: point the workflow template at `.github/static/tree-viz/` (matching the active mirror, the `update.yml` detection path and the README embed) and add a `concurrency` guard, so freshly template-loaded repos no longer loop on a path mismatch.
- `update`: exclude bot housekeeping commits (`chore: update git tree visualisation`, `chore: update CHANGELOG`) from the release-trigger commit count, so visualisation refreshes can no longer cascade into automatic re-releases.
- `release`: de-duplicate identical commit subjects and drop bot housekeeping/merge noise (`chore: update CHANGELOG`, `chore: update git tree visualisation`, merge commits) when generating a CHANGELOG entry, so re-releases no longer stack repeated lines.
- `dc-init`: fix the generated README badges (stray dash in the GitHub slug; use shields `color=` so the release and licence badges render).

All notable changes to Dev-Control will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.5.10] - 2026-05-25

### Added
- expand BATS coverage with git utilities, plugin discovery and JSON validation

### Fixed
- complete dc.bats suite and migrate residual gc_* identifiers
- scope per-project volumes by project slug

### Changed
- refactor(lib/git): dual-mode source/execute bootstrap
- chore(contain-streaming): patch libpcre3-dev to libpcre2-dev
- docs(log): index NTFS-related issues + refine 1.13-dev framing
- docs(log): introduce log/ with fuse-overlayfs/NTFS compatibility notes

## [0.5.9] - 2026-05-11 (re-release)

### Added
- bind ephemeral GPG key to fixtures so signing is testable
- add deterministic test-repo recycler
- add --blossom for surgical non-tip commit amend

### Fixed
- use docker CLI + podman socket to repair fuse-overlayfs damage
- root ENTRYPOINT to repair fuse-overlayfs/NTFS damage
- add named volumes for .gnupg/.ssh/.cache/.devcontainer to unblock postCreate
- remove chown from footer.Dockerfile to preserve rootless podman ownership
- add mode=1777 to tmpfs mount to override tmpcopyup
- mount tmpfs on /tmp and chown home dir in postCreate
- mount .vscode-server as named volume to bypass fuse-overlayfs NTFS xattr failure
- revert chown 1000:1000 back to ${CATEGORY}:${CATEGORY} in footer.Dockerfile
- chmod 777 .vscode-server to survive userns=keep-id build/run namespace mismatch
- revert conda env to python=3.12; pybedtools/HTSeq have no 3.14 builds in conda-forge/bioconda
- cd / before rm -rf of build dirs to prevent getcwd() hang
- use 1000:1000 for chown and move bashrc writes to root in footer.Dockerfile
- create .hushlogin/.bashrc as root before USER switch in footer.Dockerfile

### Changed
- perf: remove ARG BUILD_DATE cache-buster to allow step 20 to be cached
- chore: update CHANGELOG for v0.5.9 (re-release)
- chore: update conda to latest after Miniforge install in data-science build
- chore: replace pinned versions with dynamic latest fetches
- chore: update CHANGELOG for v0.5.9 (re-release)
- chore: update CHANGELOG for v0.5.9
- refactor(dc-fix): split fix-history.sh into 5 focused lib modules
- refactor(dc-fix): extract blossom mode into lib/git/blossom.sh
- chore: update git tree visualisation

## [0.5.9] - 2026-05-04 (re-release)

### Added
- bind ephemeral GPG key to fixtures so signing is testable
- add deterministic test-repo recycler
- add --blossom for surgical non-tip commit amend

### Fixed
- add mode=1777 to tmpfs mount to override tmpcopyup
- mount tmpfs on /tmp and chown home dir in postCreate
- mount .vscode-server as named volume to bypass fuse-overlayfs NTFS xattr failure
- revert chown 1000:1000 back to ${CATEGORY}:${CATEGORY} in footer.Dockerfile
- chmod 777 .vscode-server to survive userns=keep-id build/run namespace mismatch
- revert conda env to python=3.12; pybedtools/HTSeq have no 3.14 builds in conda-forge/bioconda
- cd / before rm -rf of build dirs to prevent getcwd() hang
- use 1000:1000 for chown and move bashrc writes to root in footer.Dockerfile
- create .hushlogin/.bashrc as root before USER switch in footer.Dockerfile

### Changed
- chore: update conda to latest after Miniforge install in data-science build
- chore: replace pinned versions with dynamic latest fetches
- chore: update CHANGELOG for v0.5.9 (re-release)
- chore: update CHANGELOG for v0.5.9
- refactor(dc-fix): split fix-history.sh into 5 focused lib modules
- refactor(dc-fix): extract blossom mode into lib/git/blossom.sh
- chore: update git tree visualisation

## [0.5.9] - 2026-05-01 (re-release)

### Added
- bind ephemeral GPG key to fixtures so signing is testable
- add deterministic test-repo recycler
- add --blossom for surgical non-tip commit amend

### Fixed
- use 1000:1000 for chown and move bashrc writes to root in footer.Dockerfile
- create .hushlogin/.bashrc as root before USER switch in footer.Dockerfile

### Changed
- chore: update CHANGELOG for v0.5.9
- refactor(dc-fix): split fix-history.sh into 5 focused lib modules
- refactor(dc-fix): extract blossom mode into lib/git/blossom.sh
- chore: update git tree visualisation

## [0.5.9] - 2026-04-27

### Added
- add --blossom for surgical non-tip commit amend

### Changed
- refactor(dc-fix): split fix-history.sh into 5 focused lib modules
- refactor(dc-fix): extract blossom mode into lib/git/blossom.sh
- chore: update git tree visualisation

## [0.5.8] - 2026-03-30 (re-release)

### Added
- add --push flag with reusable commit/push function
- add consolidate option to absorb newer releases into an older version
- very strict cache buster; BUILD_DATE now includes %m
- add optional Authenticode code signing via SignPath.io
- amend existing dc-init commits instead of stacking duplicates
- auto-detect and trigger build-*.yml workflows
- enforce default branch name 'main'
- harden batch mode with filtering and smart defaults
- add --exclude flag to batch/nest modes
- normalise v0.0.x → v0.1.0 with opt-out checkbox

### Fixed
- resolve CodeQL envvar-injection and code-injection alerts
- sanitize early-exit tarball_count GITHUB_ENV write
- sanitize GITHUB_ENV writes against newline injection
- remove erroneous backslash escaping in MCP config heredoc
- resolve CodeQL envvar-injection and missing-permissions alerts
- handle Windows CRLF and binary-mode prefix in SHA256SUMS.txt parsing
- exclude SHA256SUMS.txt from release assets
- unify drifted is_excluded_text_line functions
- exclude license/licence code patterns + template-loading license loop
- exclude license/licence, e.a. + fix in CHANGELOG
- anglicise checkout with App token for workflow file pushes

### Changed
- chore(containerise): add %h to ARG BUILD_DATE
- ci: force Node.js 24 for all GitHub Actions workflows
- chore: update CHANGELOG for v0.5.8
- perf: remove redundant identity setup in anglicise workflow
- Merge pull request #98 from XAOSTECH:anglicise/20260316-032939
- chore: convert American spellings to British English

## [0.5.8] - 2026-03-16

### Fixed
- exclude license/licence code patterns + template-loading license loop
- exclude license/licence, e.a. + fix in CHANGELOG
- anglicise checkout with App token for workflow file pushes

### Changed
- perf: remove redundant identity setup in anglicise workflow
- Merge pull request #98 from XAOSTECH:anglicise/20260316-032939
- chore: convert American spellings to British English

## [0.5.7] - 2026-03-15 (re-release)

### Added
- tree-viz overhaul - topo sort, variable spacing, wind slider, clickable nodes, SVG fix, mini SVG - Topological sort (Kahn's algorithm) replaces timestamp sort; merges   never appear before their parent commits - Variable row heights: 40px trunk, 80px branches for tighter layout - Dynamic canvas/SVG dimensions derived from actual position data - Wind intensity doubled + range slider (0-500%) for user control - Ctrl+click / middle-click commit nodes opens commit page (repo_url   extracted from git remote, SSH auto-converted to HTTPS) - SVG: XML-escaped title attributes (fixes unescaped quote error),   branch connection lines (Bézier curves), correct gradient per type - Mini SVG renderer with CSS sway animation for README inline embed - README embed updated: shows mini SVG with links to full SVG/HTML/data - Max-commits default changed to 0 (unlimited); fixed local-outside-fn   and duplicate --date flag issues
- add --skip flag to exclude directories from batch update
- add MEMBERS owner guard and interrupted-run recovery
- add --update mode for batch template refresh
- batch mode stash/pull/commit/push lifecycle
- integrate tree-viz generation with 30-commit threshold
- add workflow and template for automated tree generation
- overhaul interactive visualisation with waving leaves and scrollable viewport
- optimise containerise.sh flow for pre-built images
- enhance update workflow with comprehensive maintenance
- add repository update workflow
- add SHA256 checksums for GitHub-generated source archives
- add CodeQL workflow template with auto-detection
- install docs templates to docs/ subdirectory
- add global repoVars.env config for bot credentials

### Fixed
- include (re-release) in same-day CHANGELOG heading
- skip dev-control repo in batch update
- fix staging, licence priority, and pull-fail handling in batch update
- avoid hard fail on missing usb capture device
- ensure/apply automerge label for bot PRs
- drop hardcoded automated PR label
- non-fatal submodule update; fallback branch names
- submodule threshold=0 on manual run, fix subshell bug, stale default 60→10
- limit workflow edits to display text
- preserve analyse IDs; keep UK display text
- github.copilot-chat --> GitHub.copilot-chat
- honour category flag in interactive image selection
- correct Perl regex syntax using curly brace delimiters
- improve anglicise workflow exclusion patterns for license/licence conversion
- strip extensions and customizations from _minimal variant
- leave timezone empty in _minimal variant
- replace user timezone with UTC in _example and _minimal config variants
- extract current version before triggering release
- simplify gh pr create syntax to match anglicise.yml pattern
- quote multiline gh pr create body for dependency updates
- properly quote multiline gh pr create body in update.yml
- resolve YAML syntax errors in workflows
- prune container volumes on --regen to clear stale postCreateCommandMarker
- use nvm default alias in builds
- ensure nvm default path and use LTS for wrangler
- split common tools before categories and restore footer usage
- add nvm to web-dev category for wrangler dependency
- align containerise.sh to use system-wide nvm at /opt/nvm
- dynamic Node/nvm version detection to prevent hardcoded path mismatches
- pin unpinned actions and sanitize user input in workflows
- align bash-lint template with repo version (quote environment variables)
- add git clone installation for projects without packaging.sh + update org to XAOSTECH
- ALWAYS show installation instructions in dev-control workflow
- properly handle projects without packaging.sh in release workflow
- make tarball build conditional on skip_tarball input and packaging.sh existence
- replace CodeQL template with working Advanced Security workflow
- convert multi-line --body args to single-line in workflow templates
- additional YAML syntax errors in workflow templates
- YAML syntax errors in workflow templates

### Changed
- chore: update git tree visualisation
- move tree-viz to .github/static/ for GitHub Pages hosting
- feature(static.yml): tree viz page
- chore: update git tree visualisation
- tree-viz.yml: fix git add pathspec bug preventing commit
- update.yml: add new_release_threshold to bump version instead of endless re-releases
- chore: update CHANGELOG for v0.5.7 (re-release)
- chore: update CHANGELOG for v0.5.7 (re-release)
- chore: update CHANGELOG for v0.5.7 (re-release)
- chore: clean devcontainer extension defaults and minimal profile
- chore: bump actions to Node.js 24, fix anglicise false positives, apply British English fixes
- security: remove untrusted checkout merge path
- Add origin headers and template folder READMEs
- chore: update CHANGELOG for v0.5.7 (re-release)
- chore(dc-init): update workflows and actions
- chore(replace-template): fix syntax
- chore: update CHANGELOG for v0.5.7 (re-release)
- improve: use gcda-style HEAD amendment for serverless
- chore: update CHANGELOG for v0.5.7 (re-release)
- chore(web-dev): adapt comment
- chore(anglicise): licence -> licence + adapt anglicise
- chore(docs): clarify dc-init -> dc-create config flow
- chore(docs): clarify envVars
- chore(docs): move dc-alias to front  + fix typo + format
- chore(docs): mention re-releases
- chore: update CHANGELOG for v0.5.7 (re-release)
- refactor: drop common-tools and align nvm usage
- Revert "fix: add nvm to web-dev category for wrangler dependency"
- Revert "chore: update CHANGELOG for v0.5.7 (re-release)"
- Revert "chore: update CHANGELOG for v0.5.7 (re-release)"
- Revert "refactor: split common template into base and footer"
- chore: update CHANGELOG for v0.5.7 (re-release)
- chore: update CHANGELOG for v0.5.7 (re-release)
- refactor: split common template into base and footer
- chore: update CHANGELOG for v0.5.7
- chore(docs): update README

## [0.5.7] - 2026-03-13 (re-release)

### Added
- optimise containerise.sh flow for pre-built images
- enhance update workflow with comprehensive maintenance
- add repository update workflow
- add SHA256 checksums for GitHub-generated source archives
- add CodeQL workflow template with auto-detection
- install docs templates to docs/ subdirectory
- add global repoVars.env config for bot credentials

### Fixed
- limit workflow edits to display text
- preserve analyse IDs; keep UK display text
- github.copilot-chat --> GitHub.copilot-chat
- honour category flag in interactive image selection
- correct Perl regex syntax using curly brace delimiters
- improve anglicise workflow exclusion patterns for license/licence conversion
- strip extensions and customizations from _minimal variant
- leave timezone empty in _minimal variant
- replace user timezone with UTC in _example and _minimal config variants
- extract current version before triggering release
- simplify gh pr create syntax to match anglicise.yml pattern
- quote multiline gh pr create body for dependency updates
- properly quote multiline gh pr create body in update.yml
- resolve YAML syntax errors in workflows
- prune container volumes on --regen to clear stale postCreateCommandMarker
- use nvm default alias in builds
- ensure nvm default path and use LTS for wrangler
- split common tools before categories and restore footer usage
- add nvm to web-dev category for wrangler dependency
- align containerise.sh to use system-wide nvm at /opt/nvm
- dynamic Node/nvm version detection to prevent hardcoded path mismatches
- pin unpinned actions and sanitize user input in workflows
- align bash-lint template with repo version (quote environment variables)
- add git clone installation for projects without packaging.sh + update org to XAOSTECH
- ALWAYS show installation instructions in dev-control workflow
- properly handle projects without packaging.sh in release workflow
- make tarball build conditional on skip_tarball input and packaging.sh existence
- replace CodeQL template with working Advanced Security workflow
- convert multi-line --body args to single-line in workflow templates
- additional YAML syntax errors in workflow templates
- YAML syntax errors in workflow templates

### Changed
- chore: clean devcontainer extension defaults and minimal profile
- chore: bump actions to Node.js 24, fix anglicise false positives, apply British English fixes
- security: remove untrusted checkout merge path
- Add origin headers and template folder READMEs
- chore: update CHANGELOG for v0.5.7 (re-release)
- chore(dc-init): update workflows and actions
- chore(replace-template): fix syntax
- chore: update CHANGELOG for v0.5.7 (re-release)
- improve: use gcda-style HEAD amendment for serverless
- chore: update CHANGELOG for v0.5.7 (re-release)
- chore(web-dev): adapt comment
- chore(anglicise): licence -> licence + adapt anglicise
- chore(docs): clarify dc-init -> dc-create config flow
- chore(docs): clarify envVars
- chore(docs): move dc-alias to front  + fix typo + format
- chore(docs): mention re-releases
- chore: update CHANGELOG for v0.5.7 (re-release)
- refactor: drop common-tools and align nvm usage
- Revert "fix: add nvm to web-dev category for wrangler dependency"
- Revert "chore: update CHANGELOG for v0.5.7 (re-release)"
- Revert "chore: update CHANGELOG for v0.5.7 (re-release)"
- Revert "refactor: split common template into base and footer"
- chore: update CHANGELOG for v0.5.7 (re-release)
- chore: update CHANGELOG for v0.5.7 (re-release)
- refactor: split common template into base and footer
- chore: update CHANGELOG for v0.5.7
- chore(docs): update README

## [0.5.7] - 2026-03-09 (re-release)

### Added
- enhance update workflow with comprehensive maintenance
- add repository update workflow
- add SHA256 checksums for GitHub-generated source archives
- add CodeQL workflow template with auto-detection
- install docs templates to docs/ subdirectory
- add global repoVars.env config for bot credentials

### Fixed
- correct Perl regex syntax using curly brace delimiters
- improve anglicise workflow exclusion patterns for license/licence conversion
- strip extensions and customizations from _minimal variant
- leave timezone empty in _minimal variant
- replace user timezone with UTC in _example and _minimal config variants
- extract current version before triggering release
- simplify gh pr create syntax to match anglicise.yml pattern
- quote multiline gh pr create body for dependency updates
- properly quote multiline gh pr create body in update.yml
- resolve YAML syntax errors in workflows
- prune container volumes on --regen to clear stale postCreateCommandMarker
- use nvm default alias in builds
- ensure nvm default path and use LTS for wrangler
- split common tools before categories and restore footer usage
- add nvm to web-dev category for wrangler dependency
- align containerise.sh to use system-wide nvm at /opt/nvm
- dynamic Node/nvm version detection to prevent hardcoded path mismatches
- pin unpinned actions and sanitize user input in workflows
- align bash-lint template with repo version (quote environment variables)
- add git clone installation for projects without packaging.sh + update org to XAOSTECH
- ALWAYS show installation instructions in dev-control workflow
- properly handle projects without packaging.sh in release workflow
- make tarball build conditional on skip_tarball input and packaging.sh existence
- replace CodeQL template with working Advanced Security workflow
- convert multi-line --body args to single-line in workflow templates
- additional YAML syntax errors in workflow templates
- YAML syntax errors in workflow templates

### Changed
- chore(dc-init): update workflows and actions
- chore(replace-template): fix syntax
- chore: update CHANGELOG for v0.5.7 (re-release)
- improve: use gcda-style HEAD amendment for serverless
- chore: update CHANGELOG for v0.5.7 (re-release)
- chore(web-dev): adapt comment
- chore(anglicise): licence -> licence + adapt anglicise
- chore(docs): clarify dc-init -> dc-create config flow
- chore(docs): clarify envVars
- chore(docs): move dc-alias to front  + fix typo + format
- chore(docs): mention re-releases
- chore: update CHANGELOG for v0.5.7 (re-release)
- refactor: drop common-tools and align nvm usage
- Revert "fix: add nvm to web-dev category for wrangler dependency"
- Revert "chore: update CHANGELOG for v0.5.7 (re-release)"
- Revert "chore: update CHANGELOG for v0.5.7 (re-release)"
- Revert "refactor: split common template into base and footer"
- chore: update CHANGELOG for v0.5.7 (re-release)
- chore: update CHANGELOG for v0.5.7 (re-release)
- refactor: split common template into base and footer
- chore: update CHANGELOG for v0.5.7
- chore(docs): update README

## [0.5.7] - 2026-03-03 (re-release)

### Added
- add SHA256 checksums for GitHub-generated source archives
- add CodeQL workflow template with auto-detection
- install docs templates to docs/ subdirectory
- add global repoVars.env config for bot credentials

### Fixed
- prune container volumes on --regen to clear stale postCreateCommandMarker
- use nvm default alias in builds
- ensure nvm default path and use LTS for wrangler
- split common tools before categories and restore footer usage
- add nvm to web-dev category for wrangler dependency
- align containerise.sh to use system-wide nvm at /opt/nvm
- dynamic Node/nvm version detection to prevent hardcoded path mismatches
- pin unpinned actions and sanitize user input in workflows
- align bash-lint template with repo version (quote environment variables)
- add git clone installation for projects without packaging.sh + update org to XAOSTECH
- ALWAYS show installation instructions in dev-control workflow
- properly handle projects without packaging.sh in release workflow
- make tarball build conditional on skip_tarball input and packaging.sh existence
- replace CodeQL template with working Advanced Security workflow
- convert multi-line --body args to single-line in workflow templates
- additional YAML syntax errors in workflow templates
- YAML syntax errors in workflow templates

### Changed
- chore(web-dev): adapt comment
- chore(anglicise): licence -> licence + adapt anglicise
- chore(docs): clarify dc-init -> dc-create config flow
- chore(docs): clarify envVars
- chore(docs): move dc-alias to front  + fix typo + format
- chore(docs): mention re-releases
- chore: update CHANGELOG for v0.5.7 (re-release)
- refactor: drop common-tools and align nvm usage
- Revert "fix: add nvm to web-dev category for wrangler dependency"
- Revert "chore: update CHANGELOG for v0.5.7 (re-release)"
- Revert "chore: update CHANGELOG for v0.5.7 (re-release)"
- Revert "refactor: split common template into base and footer"
- chore: update CHANGELOG for v0.5.7 (re-release)
- chore: update CHANGELOG for v0.5.7 (re-release)
- refactor: split common template into base and footer
- chore: update CHANGELOG for v0.5.7
- chore(docs): update README

## [0.5.7] - 2026-02-26 (re-release)

### Added
- add SHA256 checksums for GitHub-generated source archives
- add CodeQL workflow template with auto-detection
- install docs templates to docs/ subdirectory
- add global repoVars.env config for bot credentials

### Fixed
- use nvm default alias in builds
- ensure nvm default path and use LTS for wrangler
- split common tools before categories and restore footer usage
- add nvm to web-dev category for wrangler dependency
- align containerise.sh to use system-wide nvm at /opt/nvm
- dynamic Node/nvm version detection to prevent hardcoded path mismatches
- pin unpinned actions and sanitize user input in workflows
- align bash-lint template with repo version (quote environment variables)
- add git clone installation for projects without packaging.sh + update org to XAOSTECH
- ALWAYS show installation instructions in dev-control workflow
- properly handle projects without packaging.sh in release workflow
- make tarball build conditional on skip_tarball input and packaging.sh existence
- replace CodeQL template with working Advanced Security workflow
- convert multi-line --body args to single-line in workflow templates
- additional YAML syntax errors in workflow templates
- YAML syntax errors in workflow templates

### Changed
- refactor: drop common-tools and align nvm usage
- Revert "fix: add nvm to web-dev category for wrangler dependency"
- Revert "chore: update CHANGELOG for v0.5.7 (re-release)"
- Revert "chore: update CHANGELOG for v0.5.7 (re-release)"
- Revert "refactor: split common template into base and footer"
- chore: update CHANGELOG for v0.5.7 (re-release)
- chore: update CHANGELOG for v0.5.7 (re-release)
- refactor: split common template into base and footer
- chore: update CHANGELOG for v0.5.7
- chore(docs): update README

## [0.5.7] - 2026-02-23

### Added
- add SHA256 checksums for GitHub-generated source archives
- add CodeQL workflow template with auto-detection
- install docs templates to docs/ subdirectory
- add global repoVars.env config for bot credentials

### Fixed
- align containerise.sh to use system-wide nvm at /opt/nvm
- dynamic Node/nvm version detection to prevent hardcoded path mismatches
- pin unpinned actions and sanitize user input in workflows
- align bash-lint template with repo version (quote environment variables)
- add git clone installation for projects without packaging.sh + update org to XAOSTECH
- ALWAYS show installation instructions in dev-control workflow
- properly handle projects without packaging.sh in release workflow
- make tarball build conditional on skip_tarball input and packaging.sh existence
- replace CodeQL template with working Advanced Security workflow
- convert multi-line --body args to single-line in workflow templates
- additional YAML syntax errors in workflow templates
- YAML syntax errors in workflow templates

### Changed
- chore(docs): update README

## [0.5.6] - 2026-02-22

### Added
- add fractal git tree visualisation (create-tree.sh)
- add security branch cleanup and --auto-sign flag
- amend security review issues instead of creating duplicates
- add automerge label to security-fix PRs

### Fixed
- SVG info transform arithmetic calculation
- tree-viz JSON escaping and duplicate echo bugs
- tree visualisation - CodeQL schedule, SVG rendering, relative paths
- restore correct variables in PR body template
- remove self-referential env vars and use correct shell syntax
- disable autofix automatic trigger to prevent infinite loop
- autofix script should skip env: sections and revert broken changes
- break up ${{ in env var echo to prevent parser interpretation
- prevent parser from interpreting bash array syntax as expression
- workflow validation errors
- prevent duplicate env sections and inline security script
- prevent duplicate security review issues and fix inverted logic
- trim spaces from expression capture and handle git diff errors
- security-autofix script input handling and consistency
- add env section before run when extracting vulnerable expressions
- remove expression syntax from comment
- remove ellipsis from JSON comment to avoid expression parser error
- use head/tail instead of awk to avoid GitHub Actions expression parsing
- skip PR creation when no files modified
- prevent jq backtick parsing in issue body
- ensure labels exist before PR creation
- send commit payload via gh api input
- send git tree payload via gh api input
- allow workflow_dispatch to bypass workflow_run guard
- build tree JSON properly with jq instead of string concat
- send parents as JSON array in commit API call
- use GitHub API instead of git push for workflow changes
- use create-github-app-token@v2 with all required permissions
- add explicit permission grants for GitHub App token
- remove duplicate env block in bash-lint-advanced.yml
- remove redundant git config - identity action handles this
- use relative path for local identity action
- remove invalid expression syntax from comment
- eliminate ALL multiline strings from workflow YAML
- remove heredoc syntax from workflows - use temp files
- use heredoc syntax for multiline strings in workflows
- remove broken Python code from security-autofix workflow

### Changed
- chore: update CHANGELOG for v0.5.6 (re-release)
- refactor: replace ludeeus/action-shellcheck with native shellcheck
- chore: update CHANGELOG for v0.5.6
- refactor: replace peter-evans/create-pull-request with gh CLI
- security: fix untrusted-checkout vulnerabilities in automerge workflow
- Merge pull request #91 from XAOSTECH:security/autofix-1771727196
- security: auto-fix CodeQL alerts
- Merge branch 'main' of https://github.com/XAOSTECH/dev-control
- Merge pull request #75 from XAOSTECH:security/autofix-1771725722
- Merge pull request #77 from XAOSTECH:security/autofix-1771725763
- security: auto-fix CodeQL alerts
- security: auto-fix CodeQL alerts
- Merge pull request #71 from XAOSTECH:security/autofix-1771725675
- security: auto-fix CodeQL alerts
- Merge branch 'main' of https://github.com/XAOSTECH/dev-control
- security: replace insecure regex with explicit bot allowlist + label requirement
- Merge pull request #45 from XAOSTECH/security/autofix-1771725086
- security: auto-fix CodeQL alerts
- chore: make security-autofix script executable
- refactor: move complex script to external file to avoid expression parsing issues
- chore: whitespace - trigger workflow reload
- refactor: replace Python with robust shell script for code-injection fixes
- refactor: use Python for robust code-injection vulnerability fixing
- Merge pull request #37 from XAOSTECH:security/autofix-1771640641
- security: auto-fix CodeQL alerts
- debug: add tree JSON inspection output
- sync: update security-autofix template with API approach
- debug: test API write permission
- debug: add token permission check
- sync: update security-autofix template with permission grants
- chore: sync security-autofix template with fixed workflow
- security: fix code injection in central-loader variables

## [0.5.5] - 2026-02-21 (re-release)

### Added
- use GitHub-style merge messages in automerge
- add automated security fix bot workflow

### Fixed
- restore GH_TOKEN to automerge merge step
- use xaostech-security[bot] credentials in security-autofix
- correct shields.io badge parameters and refine anglicise exclusions
- pre-create ~/.devcontainer so postCreateCommand marker can be written
- bust permissions layer cache with BUILD_DATE ARG
- remove --userns=keep-id from runArgs + prune before nest loop
- prune stale vsc-*-uid wrapper images after base build

### Changed
- Merge remote-tracking branch 'refs/remotes/pr/36'
- chore: convert American spellings to British English
- security: reduce automerge checkout attack surface
- chore: update CHANGELOG for v0.5.5 (re-release)
- security: fix YAML syntax error and pin create-pull-request action
- security: fix code injection in central-loader sed replacements
- security: fix code injection vulnerabilities in workflows
- Update CodeQL Action to v4 with automatic patch management
- Simplify CodeQL to focus on repo languages (JavaScript/YAML only)
- chore: rename codeQL
- Add auto-fix PR creation to bash-lint-advanced with xaostech-security[bot] credentials
- Fix bash-lint-advanced job outputs and create advanced CodeQL security workflow
- Fix CodeQL untrusted-checkout alert: fetch PR head from official repo
- Fix --reauthor to include target commit and detect merge topology
- Add reauthor and force resign options to dc-fix
- Sign automerge merges with xaos-bot
- chore: update CHANGELOG for v0.5.5 (re-release)
- Merge pull request #34 from XAOSTECH/anglicise/20260220-215059
- chore: convert American spellings to British English
- Fix anglicise grep quoting and ignore test-repo
- chore: update CHANGELOG for v0.5.5 (re-release)
- Add defaults-only mode for template loading
- Add app token secret name templating
- Template workflow secret name placeholders
- Add secret name and stability caching to template-loading.sh
- chore: update CHANGELOG for v0.5.5 (re-release)
- Add bot-email input and template-loading integration for bot values
- Replace xaos-bot specific values with placeholders in action template
- chore: update CHANGELOG for v0.5.5 (re-release)
- docs(readme): readability
- chore: update CHANGELOG for v0.5.5

## [0.5.5] - 2026-02-20

### Added
- add automated security fix bot workflow

### Fixed
- use xaostech-security[bot] credentials in security-autofix
- correct shields.io badge parameters and refine anglicise exclusions
- pre-create ~/.devcontainer so postCreateCommand marker can be written
- bust permissions layer cache with BUILD_DATE ARG
- remove --userns=keep-id from runArgs + prune before nest loop
- prune stale vsc-*-uid wrapper images after base build

### Changed
- security: fix YAML syntax error and pin create-pull-request action
- security: fix code injection in central-loader sed replacements
- security: fix code injection vulnerabilities in workflows
- Update CodeQL Action to v4 with automatic patch management
- Simplify CodeQL to focus on repo languages (JavaScript/YAML only)
- chore: rename codeQL
- Add auto-fix PR creation to bash-lint-advanced with xaostech-security[bot] credentials
- Fix bash-lint-advanced job outputs and create advanced CodeQL security workflow
- Fix CodeQL untrusted-checkout alert: fetch PR head from official repo
- Fix --reauthor to include target commit and detect merge topology
- Add reauthor and force resign options to dc-fix
- Sign automerge merges with xaos-bot
- chore: update CHANGELOG for v0.5.5 (re-release)
- Merge pull request #34 from XAOSTECH/anglicise/20260220-215059
- chore: convert American spellings to British English
- Fix anglicise grep quoting and ignore test-repo
- chore: update CHANGELOG for v0.5.5 (re-release)
- Add defaults-only mode for template loading
- Add app token secret name templating
- Template workflow secret name placeholders
- Add secret name and stability caching to template-loading.sh
- chore: update CHANGELOG for v0.5.5 (re-release)
- Add bot-email input and template-loading integration for bot values
- Replace xaos-bot specific values with placeholders in action template
- chore: update CHANGELOG for v0.5.5 (re-release)
- docs(readme): readability
- chore: update CHANGELOG for v0.5.5

## [0.5.4] - 2026-02-18

### Added
- automate re-release and smart CHANGELOG handling
- auto-generate CHANGELOG.md in release workflow
- extract bot identity into composite action
- attribute bot commits/merges to GitHub App identity
- auto-merge any xaos[bot] PRs without requiring automerge label
- add text replacement workflow

### Fixed
- fix user setup and switch to wget
- remove GPG_TTY literal and conflicting socket bind mount
- pre-create .ssh/.cache/.config in image; restore .gnupg chown in postCreateCommand; add --no-cache to dc-contain --base
- support v-prefixed version input, strip if present
- normalise CHANGELOG blank lines with cat -s after each edit
- add per-tag concurrency and idempotent release creation
- use GITHUB_TOKEN to push tag in dispatch path to prevent re-trigger
- skip GPG re-registration if key already present
- prevent set -e crash in GPG registration step
- use machine user (xaos-bot) identity for GPG signing and git attribution
- use personal PAT (XB_UT) for GPG key registration, fix check logic
- expose GPG key registration failures and attribute release to bot
- generate app token before checkout so credential helper uses app identity
- configure app token remote once at workflow start for all pushes
- remove invalid workflows permission key from release workflow
- workflows permission, app token push, and auto-version for release
- set git identity in Update latest tag step
- correct latest tag creation in release workflow
- apply bot identity and GPG verification to release workflow
- correct bot display name and GPG commit verification
- correct single-quote escaping in anglicise grep patterns
- use perl negative lookahead instead of whole-line filename skip
- use app display name for git user.name instead of ASCII slug
- support --auto-resolve=value and AUTO_RESOLVE=THEIRS in fix-history
- register bot GPG key unconditionally on every workflow run
- use gpg-connect-agent PRESET_PASSPHRASE for correct CI/CD signing
- use absolute PATH and ensure wrapper is accessible in commit step
- replace heredoc with printf for YAML compliance
- create GPG wrapper script for pinentry mode
- simplify GPG signing and remove .git default from exclude paths
- pass GPG environment variables to commit step
- replace heredoc with printf for valid YAML syntax
- implement proper GPG signing with passphrase caching
- add GPG_PINENTRY_MODE=loopback to enable non-interactive signing
- enable GPG signing in CI/CD with loopback pinentry mode

### Changed
- docs(readme): update command examples
- chore: update CHANGELOG for v0.5.4 (re-release)
- chore: update CHANGELOG for v0.5.4 (re-release)
- chore: update CHANGELOG for v0.5.4 (re-release)
- perf: skip build steps on duplicate run via early release check
- chore: update CHANGELOG for v0.5.4
- refactor: deduplicate commit-fetching into shared gather step
- docs(readme): update intro + usage
- Merge pull request #33 from XAOSTECH/anglicise/20260218-003720
- chore: convert American spellings to British English
- Merge pull request #32 from XAOSTECH/anglicise/20260218-001511
- chore: convert American spellings to British English
- Merge pull request #31 from XAOSTECH/replace/20260217-235313
- refactor: use xxd -p -u for cleaner hex passphrase encoding
- chore: replace text across repository
- chore: update workflows with GitHub App token integration
- chore: change anglicise workflow to run monthly and on-demand only
- docs(security): version

## [0.5.2] - 2026-02-11

### Fixed
- **Devcontainer UID mismatch with `--userns=keep-id`**:
  - Added `-u 1000` flag to `usermod` when renaming ubuntu user in Dockerfile
  - Ensures dev-tools user UID matches host UID 1000 from `--userns=keep-id` remapping
  - Fixes "Permission denied" errors on `.gnupg`, `.ssh`, `.gitconfig` during container initialisation
- **GPG directory pre-creation removed**:
  - Removed `.gnupg` pre-creation from `footer.Dockerfile` and `containerise.sh`
  - Let VS Code create `.gnupg` during initialisation with correct user ownership
  - Prevents permission mismatches when `--userns=keep-id` remaps UIDs at runtime

### Added
- **Debugging guide for conditional code paths**:
  - New lesson documenting how to identify and fix conditional branch issues in generated Dockerfiles
  - Explains how layer cache changes prove edits are recognised
  - Guidance on tracing which conditional branch executes based on STEP output

## [0.5.0] - 2026-02-08

### Added
- **Containerization modularization complete**:
  - Extracted category Dockerfile generation to `lib/container.sh`
  - Template files: `common.Dockerfile`, `footer.Dockerfile`, per-category Dockerfiles
  - `generate_category_dockerfile()` function for DRY base image building
- **Dynamic locale and timezone support**:
  - Locale and timezone now configurable from user config (not hardcoded)
  - `${LOCALE}` and `${TZ}` template variables in `common.Dockerfile`
  - Defaults to `en_US.UTF-8` and `UTC` if not specified
- **npx PATH for MCP servers**:
  - `ENV PATH` set globally in `common.Dockerfile` for Node.js binaries
  - Firecrawl and other npx-based MCP servers work out-of-the-box
  - No shell initialisation required for IDE integrations
- **Web-dev category enhancements**:
  - Wrangler (Cloudflare Workers CLI) installed globally via npm
  - Verification step added to confirm Wrangler installation
- **Config variant generation**:
  - `_example` and `_minimal` variants for tracked reference configs
  - Personal configs (Dockerfile, devcontainer.json) gitignored
  - Tracked variants use placeholder values or omit personal config

### Fixed
- **GPG signing restored**:
  - `postCreateCommand` now creates `/run/user/${uid}/gnupg` for socket mount
  - `.gnupg` directory permissions fixed (`chmod 700`, proper ownership)
  - GPG agent socket properly accessible in containers
- **dc-fix auto-push**:
  - Automatic force-push after signing operations
  - Prevents divergent branch issues requiring manual push
  - Uses `--force-with-lease` for safety
- **Sed escaping bug**:
  - Git config commands now properly escape `&` characters for sed
  - Fixes template variable substitution in footer.Dockerfile
- **Locale sed pattern**:
  - Changed from `/${LOCALE%.*}/` to `/${LOCALE}/` (parameter expansion doesn't work in templates)
  - Correctly matches `/etc/locale.gen` entries

### Changed
- **Reduced containerise.sh complexity**:
  - Line count: 1532 → 1419 (7.4% reduction)
  - Duplicate 113-line function removed (now in `lib/container.sh`)
- **Improved .gitignore handling**:
  - Personal devcontainer configs excluded from version control
  - Tracked reference variants (_example, _minimal) committed

### Technical Details
- **Code changes**: Refactored ~200 lines from monolithic script to modular library
- **New functions**:
  - `generate_category_dockerfile()`: Concatenate templates with variable substitution
  - `generate_git_config_dockerfile()`: Build git config for Dockerfile RUN
  - `generate_git_config_postcreate()`: Build git config for postCreateCommand
- **Template architecture**:
  - `common.Dockerfile`: Base layer (Ubuntu, tools, locale, nvm, Node.js)
  - `{category}.Dockerfile`: Category-specific installations
  - `footer.Dockerfile`: User setup, dev-control install, git config

### Backward Compatibility
- ✓ All existing flows functional (--base, --img, interactive)
- ✓ Legacy interactive mode unchanged
- ✓ Existing .devcontainer configurations work as before

## [0.4.0] - 2026-02-04

### Added
- **Multi-category base image support** with specialised development environments
  - Categories: game-dev, art, data-science, streaming, web-dev, dev-tools
  - Feature descriptions and GitHub source references for each category
- **Dual-mode operation**:
  - `--base --CATEGORY`: Build pre-configured category base images
  - `--img --CATEGORY`: Generate devcontainers from category base images
- **GPU acceleration & streaming features**:
  - CUDA Toolkit 13.1 support with NVIDIA hardware integration
  - FFmpeg compilation from source with NVENC/NVDEC hardware encoding
  - NGINX-RTMP streaming server integration with SRT protocol support
  - ONNX Runtime GPU acceleration for ML inference
  - YOLOv8 export and inference capabilities
- **Enhanced configuration**:
  - New options: `use_base_category`, `base_category`, `mount_wrangler`
  - Streaming options: `install_cuda`, `install_ffmpeg`, `install_nginx_rtmp`,
    `install_streaming_utils`, `enable_nvidia_devices`
  - Configuration via new YAML keys in container configuration files
- **Improved help & documentation**:
  - Category descriptions with tools and versions
  - Mode-specific usage examples
  - GitHub source paths for category base images

### Changed
- `containerise.sh` help text completely restructured for multi-category architecture
- Configuration loading refactored to support base category selection
- Command-line parsing enhanced with MODE and CATEGORY_FLAG support
- File permission: `containerise.sh` now executable (+x)

### Technical Details
- **Code changes**: +1026 lines (1080 insertions, 54 deletions)
- **New functions**:
  - `generate_category_dockerfile()`: Build category base images
  - `build_base_image()`: Execute category base image builds
  - `generate_image_devcontainer()`: Generate devcontainers from base images
- **New data structures**:
  - `BASE_IMAGE_CATEGORIES[]`: Category-to-image mappings
  - `CATEGORY_FEATURES[]`: Feature descriptions per category
  - `CATEGORY_GITHUB_PATHS[]`: Source code references

### Backward Compatibility
- ✓ Legacy interactive mode fully preserved
- ✓ Existing .devcontainer configurations unaffected
- ✓ `--defaults` and `--config FILE` options functional
- ✓ Non-category configurations work as before

### Use Cases Enabled
- **Game Development**: Godot 4.x + Vulkan SDK + SDL2 + GLFW 3.4 + CUDA
- **3D/2D Art**: Krita, GIMP, Inkscape, Blender, ImageMagick
- **Data Science**: CUDA + FFmpeg + NVIDIA acceleration
- **Live Streaming**: FFmpeg (NVENC/NVDEC) + NGINX-RTMP + ONNX Runtime
- **Web Development**: Node.js 25 (nvm) + npm + Wrangler
- **General Development**: GCC + build-essential + standard compilers

## [0.3.0] - 2026-01-26

### Fixed
- Licence detection now correctly identifies GPL-3.0 when version number is on a separate line
- Debian package Depends field now properly formatted (comma+space separated)
- Fixed library path in licences.sh (was lib/licence.sh, now lib/git/licence.sh)

### Improved
- Documentation updated with concise introduction for new users
- README.md restructured for better readability while maintaining template design

## [0.2.2] - 2026-01-24

### Changed
- Refactored release workflow to separate template from dev-control-specific workflow
- Converted American spellings to British English

### Fixed
- Expanded exclusions in anglicise workflow for CLI flags and code patterns

## [1.0.0] - 2025-01-15

### Added
- Initial release
- dev-control.sh - main orchestration script
- create-repo.sh - GitHub repository creation
- create-pr.sh - Pull request automation
- template-loading.sh - Template management
- module-nesting.sh - Submodule handling
- fix-history.sh - Git history rewriting
- alias-loading.sh - Shell alias management
- mcp-setup.sh - MCP server configuration
- containerise.sh - Dev container setup
- Shared libraries: common.sh, github.sh, git.sh, signing.sh
- Documentation templates
- GitHub issue/PR templates
- Licence templates (MIT, GPL-3.0, Apache-2.0, BSD-3-Clause)
- Workflow templates for CI/CD

### Security
- GPG commit signing support
- SSH key management

[Unreleased]: https://github.com/xaoscience/dev-control/compare/v0.5.0...HEAD
[0.5.0]: https://github.com/xaoscience/dev-control/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/xaoscience/dev-control/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/xaoscience/dev-control/compare/v0.2.2...v0.3.0
[0.2.2]: https://github.com/xaoscience/dev-control/compare/v1.0.0...v0.2.2
[1.0.0]: https://github.com/xaoscience/dev-control/releases/tag/v1.0.0

