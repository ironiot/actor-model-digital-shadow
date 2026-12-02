alias TranslinkDb.Data.{Realtime, Static, Type}
alias TranslinkDb.Query.Edge

defmodule TranslinkDb.Query.Util do
  # Trips running past midnight carry GTFS times >= 24:00 on the previous
  # service day. Those only matter for early-morning departures, and services
  # on the next day only matter late at night, so only fetch them then.
  @prev_day_until 5 * 3600
  @next_day_from 22 * 3600

  # Services needed for departures anywhere in `[from_seconds, to_seconds]`,
  # relative to `date`'s midnight. `from_seconds` may be negative.
  # This reads realtime data once per date, then the search reuses it.
  @spec services_between(Date.t(), Type.seconds(), Type.seconds()) :: Type.services()
  def services_between(date, from_seconds, to_seconds) do
    previous =
      if from_seconds <= @prev_day_until,
        do: [{Realtime.service_day(Date.add(date, -1)), -86400}],
        else: []

    next =
      if to_seconds >= @next_day_from,
        do: [{Realtime.service_day(Date.add(date, 1)), 86400}],
        else: []

    previous ++ [{Realtime.service_day(date), 0}] ++ next
  end

  @spec resolve_stop_id(integer() | String.t()) ::
          {:ok, [Type.stop_id()]} | {:error, String.t()}
  def resolve_stop_id(code) when is_integer(code) do
    case Static.stop_id_by_code(code) do
      nil -> {:error, "Stop code #{code} does not exist"}
      stop_id -> {:ok, [stop_id]}
    end
  end

  def resolve_stop_id(name) when is_binary(name) do
    case Static.stop_ids_by_name(name) do
      [] -> {:error, "Unknown stop name #{name}"}
      stop_ids -> {:ok, stop_ids}
    end
  end

  @spec ride_edges(Type.stop_id(), Type.services()) :: [Edge.t()]
  def ride_edges(stop_id, services) do
    Enum.flat_map(services, fn {service_day, day_offset} ->
      stop_id
      |> Realtime.ride_edges(service_day)
      |> Enum.map(fn ride ->
        struct(Edge, %{
          ride
          | from_departure: ride.from_departure + day_offset,
            to_arrival: ride.to_arrival + day_offset
        })
      end)
    end)
  end
end

defmodule TranslinkDb.Query.Edge do
  defstruct [:from_stop_id, :to_stop_id, :from_departure, :to_arrival, :trip_id, :date]

  @type t :: %TranslinkDb.Query.Edge{
          from_stop_id: Type.stop_id(),
          to_stop_id: Type.stop_id(),
          from_departure: Type.seconds(),
          to_arrival: Type.seconds(),
          # nil == walking
          trip_id: Type.trip_id() | nil,
          # service date of the trip, nil == walking.
          # A trip is identified by `{trip_id, date}`.
          date: Date.t() | nil
        }
end
