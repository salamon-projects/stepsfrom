Rails.application.routes.draw do
  # www.stepsfrom.com → stepsfrom.com, keeping the path and query.
  app_host = ENV.fetch("APP_HOST", "stepsfrom.com")
  constraints(host: "www.#{app_host}") do
    get "(*path)", to: redirect(status: 301) { |_params, request| "#{request.protocol}#{app_host}#{request.fullpath}" }
  end

  root "home#index"

  get "search", to: "search#show", as: :search
  resources :countries, only: :show, path: "beachfront"
  resources :destinations, only: :show
  resources :properties, only: :show
  resources :guides, only: :show

  # Outbound click to a booking site; logged, then redirected.
  get "go/:listing_id", to: "outbound#show", as: :outbound
  # A search of the area around a property no booking site is known to have.
  get "go/:listing_id/nearby", to: "outbound#nearby", as: :nearby_outbound
  # Outbound click to an activity site's search for a destination.
  get "go/activities/:provider/:destination_id", to: "outbound#activities", as: :activities_outbound

  get "how-we-verify", to: "pages#how_we_verify", as: :how_we_verify
  get "affiliate-disclosure", to: "pages#affiliate_disclosure", as: :affiliate_disclosure
  get "privacy", to: "pages#privacy", as: :privacy
  get "sitemap.xml", to: "sitemaps#show", as: :sitemap, defaults: { format: :xml }
  get "robots.txt", to: "pages#robots", as: :robots, defaults: { format: :text }
  get "llms.txt", to: "pages#llms", as: :llms, defaults: { format: :text }
  # The IndexNow key file (Indexnow.key), for Bing and other IndexNow engines.
  get "indexnow-key.txt", to: "pages#indexnow_key", as: :indexnow_key, defaults: { format: :text }

  namespace :admin do
    root "properties#index"
    get "login", to: "sessions#new", as: :login
    post "login", to: "sessions#create"
    delete "logout", to: "sessions#destroy", as: :logout
    resources :destinations, except: :show do
      post :import, on: :member
    end
    resources :imports, only: :index
    get "analytics", to: "analytics#show", as: :analytics
    resources :properties do
      member do
        post :hide
        post :unhide
        post :reclassify
        post :approve
        post :not_duplicate
      end
      resources :listings, except: %i[index show] do
        patch :confirm, on: :member
      end
    end
    resources :booking_links, only: :index do
      member do
        patch :confirm
        patch :paste
        patch :missing
        patch :reset
      end
    end
  end

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  get "up" => "rails/health#show", as: :rails_health_check
end
