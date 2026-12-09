FactoryBot.define do
  factory :campaign, class: 'Spree::Campaign' do
    sequence(:slug) { |n| "campaign-#{n}" }
    name { 'Test campaign' }
    goal_amount { 1000 }
    currency { 'USD' }
    ends_at { 30.days.from_now }
    terms_url { 'https://example.test/terms' }

    trait :live do
      after(:create) do |campaign|
        create(:reward_tier, campaign: campaign) if campaign.reward_tiers.empty?
        create(:payment_method) unless Spree::PaymentMethod.active.exists?
        campaign.reload.launch!
      end
    end
  end

  factory :reward_tier, class: 'Spree::RewardTier' do
    association :campaign
    association :variant, factory: :variant
    title { 'Tier' }
    limit { nil }
  end
end
