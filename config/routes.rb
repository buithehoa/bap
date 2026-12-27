Rails.application.routes.draw do
  # Icon preview. Development only: it has no sign-in. (The gem itself always adds
  # /rails_icons/sprite.svg, which is public but empty.)
  mount RailsIcons::Engine, at: "/rails_icons" if Rails.env.development?

  resource :session, only: :destroy
  # POST /auth/:provider is handled by the OmniAuth middleware.
  get "auth/:provider/callback" => "sessions#create",
      constraints: { provider: Regexp.union(Rails.configuration.x.sign_in_providers) }
  get "auth/failure" => "sessions#failure"

  # POST /auth/strava is handled by the OmniAuth middleware too.
  get "connect" => "connections#index"
  get "auth/strava/callback" => "connections#create"
  delete "connections/:provider" => "connections#destroy", as: :connection, constraints: { provider: /strava/ }

  get "dashboard" => "dashboard#show"
  post "dashboard/refresh" => "dashboard#refresh", as: :refresh_dashboard
  # A member's page; the id is their user id.
  resources :participants, only: :show, constraints: { id: /\d+/ } do
    post :refresh, on: :collection
  end
  resource :settings, only: :show
  resources :goals, only: %i[ index create edit update destroy ]
  get "privacy" => "privacy#show"
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  # Defines the root path route ("/")
  root "home#index"
end
