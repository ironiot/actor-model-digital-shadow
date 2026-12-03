defmodule ApiWeb.Router do
  use ApiWeb, :router

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/api", ApiWeb do
    pipe_through :api
    
    get "/", ApiController, :index

    get "/route/:orig/:dest", 
      ApiController, :route

    get "/route/:orig/:dest/:time",
      ApiController, :route_departure

    get "/route/:orig/:dest/arrive/:time",
      ApiController, :route_arrive

    get "/vehicles/:vehicle_no", 
      ApiController, :vehicles

    get "/realtime/upcoming_rides/:stop_id/:route/:time",
      ApiController, :upcoming_rides_stop_route_time

    get "/realtime/upcoming_rides/:stop_id/:route",
      ApiController, :upcoming_rides_stop_route

    get "/realtime/upcoming_rides/:stop_id",
      ApiController, :upcoming_rides_stop
  end
  
  def swagger_info do
    %{
      info: %{
        version: "1.0",
        title: "OTP-DigitalTwin"
      }
    }
  end

  scope "/api/swagger" do
    forward "/", PhoenixSwagger.Plug.SwaggerUI, otp_app: :api, swagger_file: "swagger.json"
  end
end
