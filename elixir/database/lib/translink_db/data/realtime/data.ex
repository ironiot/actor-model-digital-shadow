alias TranslinkDb.Data.Realtime.{Cache, TripSupervisor, TripManager}
alias TranslinkDb.Data.Static
alias TranslinkDb.Util.Time
alias TranslinkDb.Data.Type

defmodule TranslinkDb.Data.Realtime do
  use Supervisor

  @default_stop_status %{skipped: false, arrival_delay: 0, departure_delay: 0}

  def start_link(_) do
    Supervisor.start_link(__MODULE__, nil, name: __MODULE__)
  end

  def init(_) do
    children = [Cache, TripSupervisor, TripManager]
    Supervisor.init(children, strategy: :one_for_one)
  end

  @doc """
  Get everything needed to query ride edges on a service date.

  This reads a snapshot of that date's realtime data, which is expensive
  relative to a single lookup, so do it once per date per query
  and reuse the result for every `ride_edges/2` call.
  """
  @spec service_day(Date.t()) :: Type.service_day()
  def service_day(date) do
    %{updates: updates, reroutes: reroutes} = Cache.get(date)

    %{
      date: date,
      service: Static.date_service(date),
      updates: updates,
      reroutes: reroutes,
      reroutes_by_stop:
        reroutes
        |> Map.values()
        |> Enum.concat()
        |> Enum.group_by(& &1.from_stop_id)
    }
  end

  @doc """
  Like `TranslinkDb.Data.Static.ride_edges/2`, but for a specific date,
  with realtime updates applied:

  - Edges of cancelled trips are removed.
  - Trips with skipped stops are rerouted: they can't be boarded or alighted
    at skipped stops, but riders can still ride through them.
  - Departure and arrival times include delays.

  Times are relative to midnight of the service date.
  """
  @spec ride_edges(Type.stop_id(), Type.service_day()) :: [Type.ride_edge()]
  def ride_edges(stop_id, day) do
    %{date: date, service: service, updates: updates} = day

    stop_id
    |> Static.ride_edges(service)
    |> Enum.reject(&Map.has_key?(day.reroutes, &1.trip_id))
    |> Enum.concat(Map.get(day.reroutes_by_stop, stop_id, []))
    |> Enum.flat_map(&apply_updates(&1, date, updates))
  end

  @spec apply_updates(Type.static_ride_edge(), Date.t(), Type.updates()) :: [Type.ride_edge()]
  defp apply_updates(edge, date, updates) do
    edge = Map.put(edge, :date, date)

    # Most trips have no updates, keep that path cheap.
    case Map.get(updates, edge.trip_id) do
      nil ->
        [edge]

      %{cancelled: true} ->
        []

      %{stops: stops} ->
        from = Map.get(stops, edge.from_stop_sequence, @default_stop_status)
        to = Map.get(stops, edge.to_stop_sequence, @default_stop_status)

        [
          %{
            edge
            | from_departure: edge.from_departure + from.departure_delay,
              to_arrival: edge.to_arrival + to.arrival_delay
          }
        ]
    end
  end

  @spec trip_cancelled?(Type.trip_id(), Date.t()) :: Type.trip_cancelled?()
  def trip_cancelled?(trip_id, date \\ Time.today()) do
    case date |> Cache.get() |> Map.get(:updates) |> Map.get(trip_id) do
      nil -> false
      %{cancelled: cancelled} -> cancelled
    end
  end

  @spec stop_status(Type.trip_id(), Type.stop_sequence(), Date.t()) :: Type.stop_status()
  def stop_status(trip_id, stop_sequence, date \\ Time.today()) do
    case date |> Cache.get() |> Map.get(:updates) |> Map.get(trip_id) do
      nil -> @default_stop_status
      %{stops: stops} -> Map.get(stops, stop_sequence, @default_stop_status)
    end
  end
end
