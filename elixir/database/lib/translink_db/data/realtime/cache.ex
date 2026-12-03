alias TranslinkDb.Data.{Static, TripEdges, Type}
alias TranslinkDb.Util.Time
alias TranslinkDb.Data.Realtime.DB

defmodule TranslinkDb.Data.Realtime.Cache do
  @moduledoc """
  An LRU cache for realtime data.

  Data is stored by date, as a `t:TranslinkDb.Data.Type.realtime_day/0`.
  When a date is queried for the first time,
  load the entire data for that date.
  When the cache exceeds maximum size,
  remove the least recently used date from the cache.

  Besides the updates themselves, this derives `reroutes`:
  trips with skipped stops need different ride edges than their static ones,
  so these are computed here when updates arrive, not when queried.

  Reads go straight to ETS. Note that reading copies the whole day's data
  into the caller, so callers should read once and reuse the result
  instead of reading repeatedly. Writes are serialized through this process.
  """

  use GenServer
  @max_size 24
  @table :updates

  @default_stop_status %{skipped: false, arrival_delay: 0, departure_delay: 0}

  # `Type.stops_status` are the effective updates, to be used for querying.
  # `incoming_stops_status` are coming from the realtime fetcher,
  # that's why some fields are nil (nil means "no new information").
  # `incoming_stops_status` becomes `Type.stops_status` by applying default values.
  @type incoming_stops_status :: %{
          Type.trip_id() => %{
            Type.stop_sequence() => %{
              skipped: boolean() | nil,
              arrival_delay: Type.seconds() | nil,
              departure_delay: Type.seconds() | nil
            }
          }
        }

  # `used` maps each cached date to the logical time it was last used.
  @typep state :: %{
           clock: non_neg_integer(),
           used: %{Date.t() => non_neg_integer()}
         }

  def start_link(_) do
    GenServer.start_link(__MODULE__, nil, name: __MODULE__)
  end

  @doc "Get all realtime data of a date."
  @spec get(Date.t()) :: Type.realtime_day()
  def get(date) do
    case :ets.lookup(@table, date) do
      [{^date, day}] ->
        GenServer.cast(__MODULE__, {:touch, date})
        day

      [] ->
        GenServer.call(__MODULE__, {:load, date}, :infinity)
    end
  end

  @spec update(:trips_cancelled?, Date.t(), Type.trips_cancelled?()) :: :ok
  @spec update(:stops_status, Date.t(), incoming_stops_status()) :: :ok
  def update(table, date, updates) do
    GenServer.cast(__MODULE__, {table, date, updates})
  end

  @impl true
  def init(_) do
    @table |> :ets.new([:named_table, read_concurrency: true])
    {:ok, %{clock: 0, used: %{}}, {:continue, :load_today}}
  end

  @impl true
  def handle_continue(:load_today, state) do
    {:noreply, ensure_loaded(state, Time.today())}
  end

  @impl true
  def handle_call({:load, date}, _from, state) do
    state = state |> ensure_loaded(date) |> touch(date)
    {:reply, lookup(date), state}
  end

  @impl true
  def handle_cast({:touch, date}, state) do
    {:noreply, if(Map.has_key?(state.used, date), do: touch(state, date), else: state)}
  end

  def handle_cast({:trips_cancelled?, date, incoming}, state) do
    state = ensure_loaded(state, date)

    DB.update_trips(date, incoming)

    day = lookup(date)

    updates =
      Enum.reduce(incoming, day.updates, fn {trip_id, cancelled}, acc ->
        Map.update(
          acc,
          trip_id,
          %{cancelled: cancelled, stops: %{}},
          &%{&1 | cancelled: cancelled}
        )
      end)

    :ets.insert(@table, {date, %{day | updates: updates}})
    {:noreply, touch(state, date)}
  end

  def handle_cast({:stops_status, date, incoming}, state) do
    state = ensure_loaded(state, date)
    day = lookup(date)

    {updates, resolved} =
      incoming
      |> Enum.reject(fn {_trip_id, stops} -> stops == %{} end)
      |> Enum.reduce({day.updates, %{}}, fn {trip_id, stops}, {updates, resolved} ->
        trip = Map.get(updates, trip_id, %{cancelled: false, stops: %{}})

        trip_resolved =
          Map.new(stops, fn {stop_sequence, update} ->
            base = Map.get(trip.stops, stop_sequence, @default_stop_status)
            {stop_sequence, Map.merge(base, update, &keep_old_if_nil/3)}
          end)

        trip = %{trip | stops: Map.merge(trip.stops, trip_resolved)}
        {Map.put(updates, trip_id, trip), Map.put(resolved, trip_id, trip_resolved)}
      end)

    # Recompute from scratch, a stop that was skipped may no longer be.
    touched = Map.keys(resolved)

    reroutes =
      day.reroutes
      |> Map.drop(touched)
      |> Map.merge(build_reroutes(updates, touched))

    :ets.insert(@table, {date, %{updates: updates, reroutes: reroutes}})
    # Only persist what changed, not the entire day.
    DB.update_stops(date, resolved)

    {:noreply, touch(state, date)}
  end

  defp keep_old_if_nil(_key, old, nil), do: old
  defp keep_old_if_nil(_key, _old, new), do: new

  # Ride edges of the given trips with skipped stops, as if the skipped stops
  # allowed neither boarding nor alighting. Other trips have no entry.
  @spec build_reroutes(Type.updates(), [Type.trip_id()]) :: %{
          Type.trip_id() => [Type.static_ride_edge()]
        }
  defp build_reroutes(updates, trip_ids) do
    skipped_stops = fn trip_id ->
      for {stop_sequence, %{skipped: true}} <- updates[trip_id].stops, into: MapSet.new() do
        stop_sequence
      end
    end

    trip_ids
    |> Enum.filter(fn trip_id ->
      Enum.any?(updates[trip_id].stops, fn {_stop_sequence, status} -> status.skipped end)
    end)
    |> Static.trip_stops()
    |> Map.new(fn {trip_id, stops} ->
      skipped = skipped_stops.(trip_id)

      stops =
        Enum.map(stops, fn stop ->
          skipped? = MapSet.member?(skipped, stop.stop_sequence)

          %{
            stop
            | boardable: stop.boardable and not skipped?,
              alightable: stop.alightable and not skipped?
          }
        end)

      {trip_id, TripEdges.build(trip_id, stops)}
    end)
  end

  @spec lookup(Date.t()) :: Type.realtime_day()
  defp lookup(date) do
    [{^date, day}] = :ets.lookup(@table, date)
    day
  end

  # Load `date` from DB if not cached, evicting the LRU date if over capacity.
  # Must be done before writing to a date, otherwise the partial update
  # would be mistaken for the complete data of that date.
  @spec ensure_loaded(state(), Date.t()) :: state()
  defp ensure_loaded(state, date) do
    if :ets.member(@table, date) do
      state
    else
      updates = DB.get_updates(date)
      reroutes = build_reroutes(updates, Map.keys(updates))
      :ets.insert(@table, {date, %{updates: updates, reroutes: reroutes}})
      state |> touch(date) |> evict(date)
    end
  end

  @spec touch(state(), Date.t()) :: state()
  defp touch(%{clock: clock, used: used}, date) do
    %{clock: clock + 1, used: Map.put(used, date, clock + 1)}
  end

  @spec evict(state(), Date.t()) :: state()
  defp evict(state, keep) do
    if map_size(state.used) > @max_size do
      {lru, _} =
        state.used
        |> Map.delete(keep)
        |> Enum.min_by(fn {_date, last_used} -> last_used end)

      :ets.delete(@table, lru)
      %{state | used: Map.delete(state.used, lru)}
    else
      state
    end
  end
end
