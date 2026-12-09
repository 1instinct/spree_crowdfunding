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

Spree::Core::Engine.add_routes do
  namespace :admin do
    resources :campaigns do
      member do
        post :launch
        post :cancel
        post :finalize
        get :pledges
      end
    end
  end
end
