defmodule ApiWeb.ApiController do
  use ApiWeb, :controller
  use PhoenixSwagger

  def index(conn, _params) do
    render(conn, :help)
  end

  def route_departure(conn, 
    %{ 
      "orig" => orig,
      "dest" => dest,
      "time" => time
    }
  ) do
    render(
      conn, :route,
      orig: orig,
      dest: dest,
      time: time
    )
  end

  def route(conn, 
    %{ 
      "orig" => orig,
      "dest" => dest
    }
  ) do
    render(
      conn, :route,
      orig: orig,
      dest: dest,
      time: nil
    )
  end

  def route_arrive(conn,
    %{
      "orig" => orig,
      "dest" => dest,
      "time" => time
    }
  ) do
    render(
      conn, :route_arrive,
      orig: orig,
      dest: dest,
      time: time
    )
  end

  def vehicles(conn, %{"vehicle_no" => num}) do
    render(conn, :vehicles, num: num)
  end

  def upcoming_rides_stop_route_time(conn, 
    %{"stop_id" => stop_id, "route" => r, "time" => t}
  ) do
    render(conn, :upcoming_rides, stop_id: stop_id, route: r, time: t)
  end
  
  def upcoming_rides_stop_route(conn, 
    %{"stop_id" => stop_id, "route" => r}
  ) do
    render(conn, :upcoming_rides, stop_id: stop_id, route: r, time: nil)
  end

  def upcoming_rides_stop(conn, %{"stop_id" => stop_id}) do
    render(conn, :upcoming_rides, stop_id: stop_id, route: nil, time: nil)
  end

  swagger_path :index do
    get "/api/"
    summary "API help"
    produces "application/json"
    response 200, "Help text for the API"
  end

  swagger_path :route do
    get "/api/route/{orig}/{dest}"
    summary "Find a route between two stops"
    parameter :orig, :path, :string, "Origin stop ID", required: true
    parameter :dest, :path, :string, "Destination stop ID", required: true
    produces "application/json"
    response 200, "Route found"
  end

  swagger_path :route_departure do
    get "/api/route/{orig}/{dest}/{time}"
    summary "Find a route between two stops"
    parameter :orig, :path, :string, "Origin stop ID", required: true
    parameter :dest, :path, :string, "Destination stop ID", required: true
    parameter :time, :path, :string, "Departure time", required: true
    produces "application/json"
    response 200, "Route found"
  end

  swagger_path :route_arrive do
    get "/api/route/{orig}/{dest}/arrive/{time}"
    summary "Find a route that arrives by a given time"
    parameter :orig, :path, :string, "Origin stop ID", required: true
    parameter :dest, :path, :string, "Destination stop ID", required: true
    parameter :time, :path, :string, "Target arrival time", required: true
    produces "application/json"
    response 200, "Route found"
  end

  swagger_path :vehicles do
    get "/api/vehicles/{vehicle_no}"
    summary "Get details for a vehicle"
    parameter :vehicle_no, :path, :string, "Vehicle number", required: true
    produces "application/json"
    response 200, "Vehicle details"
  end

  swagger_path :upcoming_rides_stop_route_time do
    get "/api/realtime/upcoming_rides/{stop_id}/{route}/{time}"
    summary "List upcoming rides at a stop"
    parameter :stop_id, :path, :string, "Stop ID", required: true
    parameter :route, :path, :string, "Route", required: true
    parameter :time, :path, :string, "Time to search from", required: true
    produces "application/json"
    response 200, "Upcoming rides"
  end

  swagger_path :upcoming_rides_stop_route do
    get "/api/realtime/upcoming_rides/{stop_id}/{route}"
    summary "List upcoming rides at a stop"
    parameter :stop_id, :path, :string, "Stop ID", required: true
    parameter :route, :path, :string, "Route", required: true
    produces "application/json"
    response 200, "Upcoming rides"
  end

  swagger_path :upcoming_rides_stop do
    get "/api/realtime/upcoming_rides/{stop_id}"
    summary "List upcoming rides at a stop"
    parameter :stop_id, :path, :string, "Stop ID", required: true
    produces "application/json"
    response 200, "Upcoming rides"
  end

end
