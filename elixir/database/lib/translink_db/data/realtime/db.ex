alias TranslinkDb.Repo
alias TranslinkDb.Schema.{RtTrip, RtStopTime}
alias TranslinkDb.Data.Type
alias TranslinkDb.Util.Batch
import Ecto.Query

defmodule TranslinkDb.Data.Realtime.DB do
  @moduledoc "Util module for direct DB queries for realtime data"

  @spec get_updates(Date.t()) :: Type.updates()
  def get_updates(date) do
    # A trip may be cancelled without any stop rows, and stop rows may exist
    # without a trip row, so these are queried separately instead of joined.
    cancelled =
      from(
        trip in RtTrip,
        where: trip.date == ^date,
        select: {trip.trip_id, trip.cancelled |> coalesce(false)}
      )
      |> Repo.all()
      |> Map.new(fn {trip_id, cancelled} ->
        {trip_id, %{cancelled: cancelled, stops: %{}}}
      end)

    from(
      stop in RtStopTime,
      where: stop.date == ^date,
      select: {
        stop.trip_id,
        stop.stop_sequence,
        %{
          skipped: stop.skipped |> coalesce(false),
          arrival_delay: stop.arrival_delay |> coalesce(0),
          departure_delay: stop.departure_delay |> coalesce(0)
        }
      }
    )
    |> Repo.all()
    |> Enum.reduce(cancelled, fn {trip_id, stop_sequence, status}, acc ->
      acc
      |> Map.put_new(trip_id, %{cancelled: false, stops: %{}})
      |> update_in([trip_id, :stops], &Map.put(&1, stop_sequence, status))
    end)
  end

  @spec update_trips(Date.t(), Type.trips_cancelled?()) :: any()
  def update_trips(date, trips_cancelled) do
    opts = [
      on_conflict: :replace_all,
      conflict_target: [:trip_id, :date]
    ]

    trips_cancelled
    |> Enum.map(fn {trip_id, cancelled} ->
      %{
        trip_id: trip_id,
        date: date,
        cancelled: cancelled
      }
    end)
    |> then(&Batch.insert_all(RtTrip, &1, opts))
  end

  @spec update_stops(Date.t(), Type.stops_status()) :: any()
  def update_stops(date, stops_status) do
    opts = [
      on_conflict: :replace_all,
      conflict_target: [:trip_id, :stop_sequence, :date]
    ]

    stops_status
    |> Enum.flat_map(fn {trip_id, stops} ->
      Enum.map(stops, fn {stop_sequence, update} ->
        Map.merge(update, %{
          date: date,
          trip_id: trip_id,
          stop_sequence: stop_sequence
        })
      end)
    end)
    |> then(&Batch.insert_all(RtStopTime, &1, opts))
  end
end
