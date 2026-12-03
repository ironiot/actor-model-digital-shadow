alias TranslinkDb.Data.Type
alias TranslinkDb.Data.Static.{Cache, DB}
alias TranslinkDb.Util.Name
import ExFuzzywuzzy

defmodule TranslinkDb.Data.Static do
  @moduledoc """
  Anything that needs static data should use this module, not read DB directly.

  Is a Supervisor. On start it spawns transient workers to read
  all necessary data from DB into memory.
  """

  use Supervisor

  def start_link(_) do
    Supervisor.start_link(__MODULE__, nil, name: __MODULE__)
  end

  @impl true
  def init(_) do
    [
      :ride_edges_by_service,
      :trip_ids_by_service,
      :walk_edges,
      :service_by_date,
      :route_names,
      :trip_headsigns,
      :stop_id_by_code,
      :stop_ids_by_name,
      :stop_names
    ]
    |> Enum.map(&Supervisor.child_spec({Cache, &1}, id: &1, restart: :transient))
    |> Supervisor.init(strategy: :one_for_one)
  end

  @doc "Given a stop, get a list of stops walkable from that one."
  @spec walk_edges(Type.stop_id()) :: [Type.walk_edge()]
  def walk_edges(stop_id) do
    Cache.get(:walk_edges) |> Map.get(stop_id, [])
  end

  @doc "Given a date, get a list of active service IDs on that date."
  @spec date_service(Date.t()) :: Type.service()
  def date_service(date) do
    :service_by_date |> Cache.get() |> Map.get(date, [])
  end

  @doc "Get a route name (e.g. R4) from a trip ID."
  def route_name(trip_id) do
    Cache.get(:route_names) |> Map.get(trip_id, nil)
  end

  @doc "Get a trip headsign from its ID."
  @spec trip_headsign(Type.trip_id()) :: String.t() | nil
  def trip_headsign(trip_id) do
    Cache.get(:trip_headsigns) |> Map.get(trip_id, nil)
  end

  @doc """
  Get a list of trip IDs.

  Optional parameter to filter by date. If not provided, returns all trips.
  """
  @spec trip_ids(Date.t()) :: [Type.trip_id()]
  def trip_ids(date) do
    date
    |> date_service()
    |> Enum.flat_map(
      &(:trip_ids_by_service
        |> Cache.get()
        |> Map.get(&1, []))
    )
  end

  @spec trip_ids() :: [Type.trip_id()]
  def trip_ids() do
    :trip_ids_by_service
    |> Cache.get()
    |> Map.values()
    |> List.flatten()
  end

  @doc """
  Given a stop, get a list of stops reachable via a direct ride from that one.
  (Direct ride means not going through any other stop.)

  Ride edges depends on date, the 2nd argument is the
  list of active service IDs on the date of interest.
  Use `date_service/1` to get that list, like this:

  ```
  ride_edges(stop_id, date_service(date))
  ```

  This 2-step process (instead of `ride_edges(stop_id, date)`)
  is necessary for performance.

  These are scheduled edges only. They don't know which date they're for,
  so cancellations, delays and skipped stops are not applied.
  To search for actual rides on a date, use
  `TranslinkDb.Data.Realtime.ride_edges/2` instead.
  """
  @spec ride_edges(Type.stop_id(), Type.service()) :: [Type.static_ride_edge()]
  def ride_edges(stop_id, service) do
    Enum.flat_map(
      service,
      &(:ride_edges_by_service
        |> Cache.get()
        |> Map.get(&1, %{})
        |> Map.get(stop_id, []))
    )
  end

  @doc """
  Get the stops of trips, ordered by stop sequence.

  Unlike the rest of this module, this is read from DB on every call
  (there is too much data to keep in memory), so only use it for few trips.
  """
  @spec trip_stops([Type.trip_id()]) :: %{Type.trip_id() => [Type.trip_stop()]}
  def trip_stops(trip_ids) do
    DB.trip_stops(trip_ids)
  end

  @doc "Get a list of all stop IDs."
  @spec stop_ids() :: [Type.stop_id()]
  def stop_ids() do
    :stop_id_by_code |> Cache.get() |> Map.values()
  end

  @doc """
  Get a stop ID by its code.

  Stop code is the number printed on bus stop signs.
  Stop ID is TransLink's internal that no one knows, but is used by the database.
  """
  @spec stop_id_by_code(Type.stop_code()) :: Type.stop_id() | nil
  def stop_id_by_code(code) do
    :stop_id_by_code |> Cache.get() |> Map.get(code)
  end

  @doc """
  Get a list of stop IDs by name, using fuzzy string matching.

  E.g. "new west" -> the stop IDs of

  - New Westminster Station @ Bay 1
  - New Westminster Station @ Bay 9
  - New Westminster Station @ Bay 3
  - New Westminster Station @ Bay 2
  - New Westminster Station @ Bay 4
  - New Westminster Station @ Bay 5
  - New Westminster Station @ Bay 7
  - New Westminster Station @ Bay 8
  - New Westminster Station @ Unloading Only
  - New Westminster Station @ Platform 2
  - New Westminster Station @ Platform 1
  - Westbound 8th Ave @ New Westminster Secondary

  The last one is probably not what you intended.
  It's not magic. If you use imprecise names, expect imprecise results.
  """
  @spec stop_ids_by_name(String.t()) :: [Type.stop_id()]
  def stop_ids_by_name(searched_name) do
    searched_name = Name.normalize(searched_name)

    :stop_ids_by_name
    |> Cache.get()
    |> Enum.map(fn {stop_name, stop_ids} ->
      Task.async(fn ->
        %{
          match: partial_ratio(searched_name, stop_name),
          stop_ids: stop_ids
        }
      end)
    end)
    |> Enum.map(&Task.await/1)
    |> Enum.group_by(& &1.match, & &1.stop_ids)
    |> Enum.sort_by(fn {match, _ids_groups} -> match end, :desc)
    |> then(
      &with [{_match, ids_groups} | _] <- &1 do
        Enum.concat(ids_groups)
      end
    )
  end

  @doc "Get a stop name from its ID."
  @spec stop_name(Type.stop_id()) :: String.t()
  def stop_name(id) do
    :stop_names |> Cache.get() |> Map.get(id)
  end
end
