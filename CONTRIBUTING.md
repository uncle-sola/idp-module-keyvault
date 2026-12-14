# Contributing

## Making a change

1. Create a branch in this repo. Pull requests from forks can't run the apply tests.
2. Change the module and its tests together.
3. Run `./scripts/tf.sh validate`, `./scripts/tf.sh test plan` and `./scripts/tf.sh docs`.
4. Open a pull request. Every check has to pass before it can be merged.

## Tests

Every `idp-module-*` repo must have all three. CI fails if one is missing.

| Test | What it is for |
|---|---|
| `tests/plan.tftest.hcl` | What the module would create, and which inputs it refuses. The provider is mocked, so it needs no Azure access. Put most tests here |
| `tests/apply.tftest.hcl` | Creates a real vault and reads it back, to prove that Azure accepts and keeps the settings |
| `tests/idempotency/` | Applies the module with every feature on and plans again. The second plan must have no changes |

When you add an input, add a plan test for its default, one for an override, and one for each value
its validation refuses. If it changes a setting in Azure, use it in `tests/idempotency` and check it
in the apply tests too.

The apply tests create resources in `dev-idp-uks-rg-moduletest` and tag them with `test_run_id`. CI
deletes anything a run leaves behind. Deleted test vaults stay soft-deleted for 7 days, because the
test identity isn't allowed to purge them.

If a test run on your machine is interrupted, find what it left with:

```bash
az resource list --resource-group dev-idp-uks-rg-moduletest --query "[].{name:name, run:tags.test_run_id}" --output table
```

## Releases

Merging to `main` tags a release, unless only docs, tests, examples, scripts or workflows changed.
The commit messages decide the version:

| Commit message | Release |
|---|---|
| `fix: ...` or anything else | Patch |
| `feat: ...` | Minor |
| `feat!: ...` or `BREAKING CHANGE` | Major |

Removing or renaming an input or output, or anything that makes Azure replace a vault, is a breaking
change.

## First-time setup

`./scripts/setup-github-identity.sh` creates the test resource group, the identity the apply tests
sign in with, and the `module-test` GitHub environment. The identity has no client secret and no
access outside the test resource group.
