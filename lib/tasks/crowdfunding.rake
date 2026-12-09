namespace :crowdfunding do
  desc 'Finalize every live campaign whose deadline has passed (idempotent; schedule it from the host)'
  task finalize_due: :environment do
    campaigns = SpreeCrowdfunding::Finalizer.due.to_a
    puts "crowdfunding:finalize_due: #{campaigns.size} campaign(s) due"
    campaigns.each do |campaign|
      puts "  #{campaign.slug}: #{SpreeCrowdfunding::Finalizer.call(campaign)}"
    end

    # Retry refunds that failed earlier on campaigns that are already final.
    Spree::Campaign.where(status: %w[funded failed canceled])
                   .where(id: Spree::Pledge.where(status: 'pledged').select(:campaign_id)).find_each do |campaign|
      puts "  #{campaign.slug} (retry pending pledges): #{SpreeCrowdfunding::Finalizer.call(campaign)}"
    end
  end

  desc 'Record pledges for completed tier orders that have none (retry after a failure at checkout)'
  task record_missing: :environment do
    tier_variants = Spree::Variant.where(crowdfunding_reward: true).select(:id)
    orders = Spree::Order.complete.joins(:line_items).where(spree_line_items: { variant_id: tier_variants })
                         .where.not(id: Spree::Pledge.select(:order_id)).distinct
    orders.find_each do |order|
      pledge = SpreeCrowdfunding::PledgeRecorder.call(order)
      puts "  order #{order.number}: #{pledge&.status || 'no tiers'}"
    end
  end

  desc 'Rebuild pledged_amount and backers_count for every campaign from its pledges'
  task recount: :environment do
    Spree::Campaign.find_each do |campaign|
      campaign.recount!
      puts "  #{campaign.slug}: #{campaign.backers_count} backers, #{campaign.pledged_amount}"
    end
  end
end
