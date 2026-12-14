# Workflow Templates

These workflow templates are maintained in `dev-control` and consumed by `dc init` when generating repository scaffolding.

This README is for maintainers editing templates in this repo. It is not copied into generated target repositories.

## Included Workflows

- `init.yml`: initial repository/docs/license/bootstrap workflow with placeholder replacement.
- `remote-init.yml`: example caller for the reusable central loader workflow.
- `bash-lint.yml`: baseline bash linting for push/PR/manual runs.
- `bash-lint-advanced.yml`: ShellCheck analysis, annotations and suggestions. Deterministic repairs are delegated to `auto-remediate.yml`.
- `auto-remediate.yml`: deterministic ShellCheck diff-patches and shfmt fixes, plus hardcoded CodeQL pattern fixes.
- `codeql.yml`: advanced code scanning on PR/schedule/manual.
- `validate-pr.yml`: unprivileged PR validation gate used by automerge.
- `automerge.yml`: privileged merge workflow triggered after successful `Validate PR for Automerge`.
- `dependabot-automerge.yml`: `pull_request`-triggered Dependabot author guard using `GITHUB_TOKEN` to label and approve eligible PRs.
- `anglicise.yml`: automated UK spelling updates with PR creation.
- `replace.yml`: search/replace automation with PR creation.
- `humanise.yml`: reflow editor/AI hard-wrapped comments and prose onto single logical lines, with PR creation.
- `keygen.yml`: one-click bot GPG key rotation via workflow dispatch — generates a new key pair, sets the private key and passphrase as org/repo secrets, and registers the public key to the bot account. Requires the GitHub App to have Secrets read/write permission at the org level.
- `update.yml`: scheduled/manual dependency/repo maintenance automation.
- `release.yml`: release/tag/changelog automation.
- `sign-artifacts.yml`: reusable Authenticode code signing via SignPath.io (called standalone or from release.yml).
- `security-autofix.yml`: per-alert CodeQL remediation with hardcoded fixes, reuse of existing Copilot Autofix suggestions, Agentic Autofix assignment and a Copilot SWE issue fallback.
- `tree-viz.yml`: generate the git tree visualisation and commit it to `.github/static/tree-viz/` (manual dispatch or called by `update.yml`).

## Requisites by Template

- Needs bot app credentials (`anglicise`, `replace`, `humanise`, `update`, `release`):
`{{BOT_APP_ID_SECRET}}`, `{{BOT_PRIVATE_KEY_SECRET}}`.
- The `bash-lint-advanced.yml` workflow needs no app credentials or Copilot token; it is analysis-only.
- Copilot SWE fallback for `security-autofix.yml` optionally uses `{{COPILOT_AGENT_TOKEN_SECRET}}`; if unset, it falls back to `{{USER_TOKEN_SECRET}}`. Installation-only GitHub App tokens cannot start agent tasks.
- Needs identity signing inputs (templates using the identity action):
`{{GPG_PRIVATE_KEY_SECRET}}`, `{{GPG_PASSPHRASE_SECRET}}`, `{{USER_TOKEN_SECRET}}`, and `vars.BOT_NAME`.
- Bot-guard templates use exact bot login values from `repoVars.env`:
  `{{BOT_APP_LOGIN}}` and `{{BOT_SYSTEM_LOGIN}}`. If `BOT_APP_LOGIN` is unset, `dc init` derives `<BOT_NAME>[bot]`; `BOT_SYSTEM_LOGIN` remains optional.
- `codeql.yml` and `security-autofix.yml` require Code Scanning/Advanced Security features to be enabled.
- `security-autofix.yml` also retries open alerts on a daily schedule and accepts `alert_numbers` plus `force_retry` workflow-dispatch inputs for targeted reruns.
- Assigning a tracked security issue to `xaos-bot` triggers the `issues.assigned` serverless workflow route. The route first assigns the linked CodeQL alert to `github-agentic-autofix[bot]`; if that fails or no linked alert is found, it dispatches `security-autofix.yml` for targeted or full remediation. No standing GitHub App server or Marketplace publication is required.
- `security-autofix.yml` needs `{{SECURITY_APP_ID_SECRET}}` and `{{SECURITY_PRIVATE_KEY_SECRET}}` for CodeQL and commit REST access.
- For Copilot SWE fallback, set `{{COPILOT_AGENT_TOKEN_SECRET}}` to a fine-grained PAT or OAuth/user-to-server token that can start agent tasks and assign issues. GitHub App installation tokens are not accepted by the agent tasks API. The template falls back to `{{USER_TOKEN_SECRET}}` if no dedicated Copilot token is configured.
- Agentic Autofix assignment is automatic for unresolved CodeQL alerts when Copilot SWE is enabled and the repository or organization policy allows Agentic Autofix. Repository or organization administrators may need to enable Agentic Autofix in GitHub settings and provide a fine-grained PAT or GitHub App user-to-server token; GitHub App installation-only tokens cannot assign the alert.
- `automerge.yml` depends on `validate-pr.yml` and uses local action path `./.github/actions/identity` in generated repos.
- `sign-artifacts.yml` and code signing in `release.yml` require org variable `SIGNPATH_ORG_ID`, org secret `SIGNPATH_API_TOKEN`, and repo variable `SIGNPATH_PROJECT_SLUG`. See [docs/SIGNING.md](../docs/SIGNING.md).
- `remote-init.yml` is an example workflow calling `xaoscience/dev-control/.github/workflows/central-loader.yml@main`; adjust owner/ref for your environment.

For template conventions and broader context, see the templates folders in:
<https://github.com/XAOSTECH/dev-control>
