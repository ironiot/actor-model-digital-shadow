alias TranslinkDb.Data.{Type, Static}
alias TranslinkDb.Util.Time
alias TranslinkDb.Query.{Edge, Util}

defmodule TranslinkDb.Query.UpcomingRides do
  @spec get(Type.stop_id() | Type.stop_code(), String.t() | nil, DateTime.t()) ::
          [map()] | {:error, String.t()}
  def get(stop, route \\ nil, datetime \\ Time.now()) do
    with {:ok, stop_ids} <- Util.resolve_stop_id(stop) do
      {date, seconds} = Time.split(datetime)
      services = Util.services_between(date, seconds, seconds)

      stop_ids
      |> Enum.flat_map(&Util.ride_edges(&1, services))
      |> Enum.filter(&(&1.from_departure >= seconds))
      |> Enum.filter(&if(route, do: Static.route_name(&1.trip_id) == route, else: true))
      |> Enum.sort_by(& &1.from_departure)
      |> Enum.take(3)
      |> Enum.map(&display(&1, seconds))
    end
  end

  @spec display(Edge.t(), Type.seconds()) :: map()
  defp display(edge, now_seconds) do
    %{
      in: Time.humanize(edge.from_departure - now_seconds),
      trip: Static.trip_headsign(edge.trip_id)
    }
  end
end
