class CreateSpreeCrowdfunding < ActiveRecord::Migration[6.1]
  def change
    create_table :spree_campaigns do |t|
      t.string :slug, null: false
      t.string :name, null: false
      t.text :summary
      t.text :story
      t.decimal :goal_amount, precision: 12, scale: 2, null: false
      t.string :currency, null: false
      t.datetime :starts_at
      t.datetime :ends_at
      t.string :status, null: false, default: 'draft'
      t.string :funding_model, null: false, default: 'all_or_nothing'
      t.decimal :fee_percent, precision: 6, scale: 3, null: false, default: 2.9
      t.decimal :fee_fixed, precision: 10, scale: 2, null: false, default: 0.30
      t.string :terms_url
      t.text :fine_print
      t.decimal :pledged_amount, precision: 12, scale: 2, null: false, default: 0
      t.integer :backers_count, null: false, default: 0
      t.datetime :finalized_at
      t.timestamps
    end
    add_index :spree_campaigns, :slug, unique: true
    add_index :spree_campaigns, %i[status ends_at]

    create_table :spree_reward_tiers do |t|
      t.references :campaign, null: false, index: true
      t.references :variant, null: false, index: { unique: true }
      t.string :title, null: false
      t.text :description
      t.integer :position, null: false, default: 0
      t.integer :limit
      t.boolean :ships, null: false, default: true
      t.timestamps
    end

    create_table :spree_pledges do |t|
      t.references :campaign, null: false, index: true
      t.references :order, null: false, index: { unique: true }
      t.decimal :amount, precision: 12, scale: 2, null: false
      t.decimal :refunded_amount, precision: 12, scale: 2, null: false, default: 0
      t.string :status, null: false, default: 'pledged'
      t.string :display_name
      t.timestamps
    end
    add_index :spree_pledges, %i[campaign_id status]

    # The flag that makes an ordinary variant a reward tier. Normal variants keep the defaults.
    add_column :spree_variants, :crowdfunding_reward, :boolean, null: false, default: false
    add_column :spree_variants, :crowdfunding_campaign_id, :bigint
    add_index :spree_variants, :crowdfunding_campaign_id
  end
end
