# spree_crowdfunding

Crowdfunding campaigns for Spree 4.x: a goal, a deadline, reward tiers and live progress, built on the cart, stock, checkout and payments Spree already has. A pledge is an ordinary Spree order. Tiers are ordinary product variants carrying a flag, so normal products keep selling on the same store.

Status: in development (phase 1).

## What it does

- Campaigns with a goal (amount and currency) and a deadline, both edited per campaign in the Spree admin. Nothing is hardcoded.
- Reward tiers: an ordinary variant with `crowdfunding_reward` set and a `crowdfunding_campaign_id`. A tier's cap is the variant's Spree stock, so a sold-out tier is unavailable and two buyers cannot take the last unit.
- Pledges: a completed order containing tiers. The pledge amount is the order `item_total` (shipping and tax are not counted toward the goal).
- Immediate capture: the backer is charged at checkout.
- Finalizing: if the goal is met, pledges become `collected` and shipments unlock. If it is missed (`all_or_nothing`), every backer is refunded the amount charged **minus the payment processing fee**, and the order is canceled and restocked.
- A public JSON API for progress, fees, Terms and Conditions link and fine print.
- Admin: campaign list, form with tiers, Launch, Finalize now, Cancel, pledge list and a CSV export for fulfillment.

## Install

```ruby
gem 'spree_crowdfunding', github: '1instinct/spree_crowdfunding'
```

```sh
bundle install
bundle exec rails spree_crowdfunding:install:migrations
bundle exec rails db:migrate
```

The migration adds three tables and two columns on `spree_variants` (`crowdfunding_reward`, `crowdfunding_campaign_id`, default false and null, so existing variants are unchanged). Postgres is required (the finalizer uses advisory locks).

Hosts on the classic autoloader are supported: the API controller names its superclass in full.

## Fees and refunds

Each campaign has `fee_percent` and `fee_fixed` (defaults 2.9 and 0.30, Stripe's standard card rate; check them against your own Stripe pricing). On a missed goal each backer is refunded

    amount charged - (amount charged x fee_percent / 100 + fee_fixed)

rounded half up to the currency, never below zero. The fee is computed on the amount actually charged (items, shipping and tax), because that is what the processor charged a fee on. Fee settings, currency and funding model are locked once a campaign launches so the rule backers were shown cannot change. The rule is part of the public API before anyone pledges.

## Terms and fine print

Each campaign has a `terms_url` (required to launch, http or https) and free text `fine_print`. The API's `fine_print` is your text followed by a generated sentence stating the refund-minus-fees rule from the campaign's current settings, so the text and the rule cannot disagree.

**Default copy needs legal review.** The only built-in wording is the generated refund rule sentence (`Spree::Campaign#refund_rule_text`) and the helper text in the admin form. It is a plain statement of what the code does, not reviewed legal wording. Have a lawyer review it, your `fine_print` and your Terms and Conditions before launching a real campaign; this gem makes no claim that any text is compliant in any jurisdiction.

## Finalizing (you schedule it)

Nothing in the gem schedules itself and the public API never changes a campaign. Run the task from whatever scheduler your host has (Heroku Scheduler, cron, a Kubernetes CronJob, a worker):

```sh
bundle exec rake crowdfunding:finalize_due
```

It finalizes every live campaign whose deadline has passed, and retries refunds that failed earlier. It is idempotent and safe to run often or from two processes at once. The same logic is `SpreeCrowdfunding::Finalizer.call(campaign)`, and admins have a Finalize now action.

Other tasks: `rake crowdfunding:record_missing` records pledges for completed tier orders that have none (a retry for a checkout that failed after completion), and `rake crowdfunding:recount` rebuilds counters from pledges.

## API

Public, no auth. JSON:API style envelope. Cached 15 seconds.

| Method | Path |
|---|---|
| GET | `/api/v2/storefront/crowdfunding/campaigns` (live and funded) |
| GET | `/api/v2/storefront/crowdfunding/campaigns/:slug` |

Attributes: `slug`, `name`, `summary`, `story`, `image_url`, `status`, `currency`, `goal_amount`, `pledged_amount`, `backers_count`, `percent_funded` (integer, may exceed 100), `starts_at`, `ends_at`, `seconds_left` (0 when over), `open` (accepting pledges now), `funding_model`, `terms_url`, `fine_print`, `fees` (`percent`, `fixed`, `currency`) and `tiers` (`id`, `variant_id`, `title`, `description`, `price`, `limit`, `claimed`, `remaining`, `sold_out`). Money is a decimal string. Draft and canceled campaigns are 404. Backer identities and order data are never returned.

## Cart rules

Backers pledge by adding a tier's variant to the cart with the standard Storefront API and checking out normally.

- A tier can be added only while its campaign is live and inside its start and end times; checkout is refused if the campaign has closed in the meantime.
- A tier order holds tiers of one campaign only. Ordinary products are sold on the same store but not in the same order as a tier (a clear error is returned).
- Checkout of ordinary products is untouched.
- Shipments of a pledge order stay pending while the campaign is live.

## Admin

Menu entry Crowdfunding. Launch needs at least one tier whose product is available, a future deadline, a goal above zero, a terms URL and an active payment method. A tier is created from a title and price (an ordinary Spree product is created for it) or by giving the ID of an existing variant. Once a campaign is live, goal and deadline can still be edited; fees, currency, funding model, tier set, caps and tier prices are fixed.

## Development

```sh
bundle install
DB=postgres bundle exec rake test_app
cd spec/dummy && RAILS_ENV=test bundle exec rails spree_crowdfunding:install:migrations db:migrate && cd ../..
bundle exec rspec
```
