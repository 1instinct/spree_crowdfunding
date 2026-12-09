# CI/CD

## What runs when

| Trigger | Job | What it does |
| --- | --- | --- |
| pull request, push to `main` | `test` | Ruby 2.7, Postgres 14 service, `bundle install`, `DB=postgres bundle exec rake test_app` (generates the dummy app), then `bundle exec rspec` |
| pull request | `version` | Fails if code changed since the last tag but the version was not bumped |
| push to `main`, after `test` passes | `release` | Creates tag `vX.Y.Z` and a GitHub Release with generated notes if that tag does not exist yet |

Workflows: `.github/workflows/ci.yml` and `.github/workflows/release.yml` (called by `ci.yml`; only the
`release` job has `contents: write`). Dependabot (`.github/dependabot.yml`) opens one grouped weekly PR for bundler and one
for GitHub Actions. `Gemfile.lock` is gitignored, so CI resolves fresh each run; the Gemfile pins
(`json < 2.7`, `concurrent-ruby < 1.3.5`, `redis ~> 4.0`) keep that working on Ruby 2.7.

This repo has no private dependencies (`spree` is public), so CI needs no token.

### Cold SassC cache retry

Admin specs fail once on a cold SassC asset cache (`Incompatible units: 'px' and 'em'`) and pass on
rerun. `.github/scripts/rspec-retry.sh` runs rspec, and if examples failed it reruns only those once
and emits a warning annotation. A failure that survives the rerun fails the job; a run that fails without
recording any failed example (load error) is never retried. Side effect: a genuinely flaky spec is also
retried once. Look for the warning annotation on green runs.

## Releasing

Consumers pin git revisions, so a release is a git tag plus a GitHub Release. Nothing is published to a registry.

1. Bump `VERSION` in `lib/spree_crowdfunding/version.rb` in the same PR as the change (semver).
2. Merge to `main`. CI runs the tests, then `release` creates `vX.Y.Z` at the merge commit and a Release with generated notes.

The rule (`.github/scripts/version-check.sh`), with `vX.Y.Z` from `version.rb`:

- tag missing: release it;
- tag exists and `app/ config/ db/ lib/ *.gemspec` are unchanged since it: nothing to do (docs, specs, CI and Gemfile changes need no bump);
- tag exists and those paths changed: fail with "version was not bumped". The PR `version` job shows this before merge.

CI never re-tags: an existing tag is never moved or overwritten. The first merge of the CI PR
creates `v0.0.1` for the current code.

To publish to RubyGems later, add a step to the `release` job after the tag is created: `gem build *.gemspec` and
`gem push` using a `RUBYGEMS_API_KEY` secret (or trusted publishing with `id-token: write`). Not done here.

## How consumers bump their pin

Consumers use `gem 'spree_crowdfunding', github: '1instinct/spree_crowdfunding', branch: 'main'`, locked by `Gemfile.lock`:

```
bundle update spree_crowdfunding   # then commit Gemfile.lock
```

To pin a release instead of tracking `main`, use `tag: 'vX.Y.Z'` in place of `branch: 'main'`.

## Private dependency access

This repo is private. A consuming repo's CI (and any image build) must be able to fetch it. Create a fine-grained
personal access token or GitHub App token with read-only Contents on the private 1instinct repos
(`spree_experiments`, `spree_questionnaires`, `spree_crowdfunding`, `experiments-js`) and store it in the consuming repo as the Actions
secret **`PRIVATE_DEPS_TOKEN`**. Then expose it to Bundler: `BUNDLE_GITHUB__COM: x-access-token:${{ secrets.PRIVATE_DEPS_TOKEN }}`.
Dependabot in the consuming repo needs the same name in its separate Dependabot secrets. A deploy key is an alternative but only covers one repo.
This repo does not create or manage that secret.
