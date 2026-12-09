Spree::Core::Engine.add_routes do
  namespace :api, defaults: { format: 'json' } do
    namespace :v2 do
      namespace :storefront do
        namespace :crowdfunding do
          resources :campaigns, only: %i[index show], param: :slug
        end
      end
    end
  end
end
