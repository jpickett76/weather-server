Rails.application.routes.draw do
  get "up" => "rails/health#show"

  namespace :v1 do
    get "status", to: "status#show"
    resources :devices, only: :create
    resource :device, only: %i[show update destroy], controller: "device" do
      post :test_push
    end
    resources :places, only: %i[index create update destroy]
    get "weather", to: "weather#show"
    get "alerts", to: "alerts#index"
    get "radar", to: "radar#show"
    get "rivers", to: "rivers#index"
    get "geocode", to: "geocode#index"
    get "push/config", to: "push#settings"
    get "push/sw.js", to: "push#service_worker", format: false
  end
end
