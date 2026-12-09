require 'spec_helper'

# Real concurrency: two threads on separate database connections complete orders for the last
# unit of a capped tier. Transactional fixtures would hide the row locks, so this group commits
# for real and truncates afterwards.
RSpec.describe 'Two backers racing for the last unit', use_transactional_fixtures: false do
  after do
    conn = ActiveRecord::Base.connection
    tables = conn.tables - %w[schema_migrations ar_internal_metadata]
    conn.execute("TRUNCATE #{tables.map { |t| conn.quote_table_name(t) }.join(', ')} RESTART IDENTITY CASCADE")
  end

  it 'lets exactly one complete, leaving no negative stock and one pledge' do
    campaign = create(:campaign, :live)
    variant = create(:variant, price: 25)
    create(:reward_tier, campaign: campaign, variant: variant, limit: 1)
    order_ids = Array.new(2) { build_checkout(variant).id }

    start = Queue.new
    threads = order_ids.map do |id|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          start.pop
          try_complete(Spree::Order.find(id))
        end
      end
    end
    2.times { start << true }
    outcomes = threads.map(&:value)

    expect(outcomes.count(true)).to eq 1
    expect(stock_for(variant)).to eq 0
    expect(Spree::StockItem.where(variant_id: variant.id).where('count_on_hand < 0')).to be_empty
    expect(Spree::Pledge.where(status: 'pledged').count).to eq 1
    expect(campaign.reload.backers_count).to eq 1
    expect(Spree::Order.where(state: 'complete').count).to eq 1
  end
end
