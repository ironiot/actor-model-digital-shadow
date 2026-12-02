alias TranslinkDb.Data.{Realtime, Static, Type}
alias TranslinkDb.Util.Time

defmodule TranslinkDb.Query.BestRoute do
  defmodule Edge do
    defstruct [:from_stop_id, :to_stop_id, :from_departure, :to_arrival, :trip_id, :date]

    @type t :: %Edge{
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

    def display(
          %Edge{
            from_stop_id: from_stop_id,
            to_stop_id: to_stop_id,
            from_departure: from_departure,
            to_arrival: to_arrival,
            trip_id: trip_id
          },
          date
        ) do
      %{
        from: Static.stop_name(from_stop_id),
        to: Static.stop_name(to_stop_id),
        departure: date |> Time.join(from_departure) |> Time.humanize(),
        duration: Time.humanize(to_arrival - from_departure),
        via:
          case trip_id do
            nil -> "Walking"
            id -> Static.trip_headsign(id)
          end
      }
    end

    def display(msg, _) when is_binary(msg), do: msg
  end

  defmodule Node do
    defstruct [:best_arrival, :stop_id, :prev]

    @type t :: %Node{
            best_arrival: Type.seconds(),
            stop_id: Type.stop_id(),
            prev: %{node: t(), edge: Edge.t()} | nil
          }

    @spec construct_path(t()) :: [Edge.t() | String.t()]
    def construct_path(node) do
      construct_path(node, [])
    end

    defp construct_path(%Node{prev: nil}, acc) do
      acc
    end

    defp construct_path(%Node{prev: prev}, []) do
      construct_path(prev.node, [prev.edge])
    end

    defp construct_path(
           %Node{prev: prev},
           acc = [
             %Edge{
               trip_id: trip_id,
               date: date,
               to_stop_id: to_stop_id,
               from_departure: from_departure,
               to_arrival: to_arrival
             }
             | rest
           ]
         ) do
      construct_path(
        prev.node,
        if trip_id == prev.edge.trip_id and date == prev.edge.date do
          # same trip, combine
          [
            %Edge{
              trip_id: trip_id,
              date: date,
              from_stop_id: prev.edge.from_stop_id,
              to_stop_id: to_stop_id,
              from_departure: prev.edge.from_departure,
              to_arrival: to_arrival
            }
            | rest
          ]
        else
          case from_departure - prev.edge.to_arrival do
            0 ->
              [prev.edge | acc]

            seconds ->
              [
                prev.edge,
                "Wait #{Time.humanize(seconds)}"
                | acc
              ]
          end
        end
      )
    end
  end

  defmodule NodePQ do
    defstruct [
      # for loop up by id
      :map,
      # for fast min removal
      :queue,
      # there's no fast way to remove from a PQ,
      # so changing priority means inserting a new entry
      # and marking the old one as stale
      :stale
    ]

    @type t :: %NodePQ{
            map: %{Type.stop_id() => Node.t()},
            queue: PriorityQueue.t(),
            stale: MapSet.t()
          }

    @spec new() :: t()
    def new() do
      %NodePQ{
        map: Map.new(),
        queue: PriorityQueue.new(),
        stale: MapSet.new()
      }
    end

    @spec update(Node.t(), t()) :: t()
    def update(
          node = %Node{stop_id: stop_id, best_arrival: best_arrival},
          priority_queue = %NodePQ{map: map, queue: queue, stale: stale}
        ) do
      case Map.fetch(map, stop_id) do
        :error ->
          %NodePQ{
            map: map |> Map.put(stop_id, node),
            queue: queue |> PriorityQueue.put(best_arrival, node),
            stale: stale
          }

        {:ok, old_node} ->
          if best_arrival < old_node.best_arrival do
            %NodePQ{
              map: map |> Map.put(stop_id, node),
              queue: queue |> PriorityQueue.put(best_arrival, node),
              stale: stale |> MapSet.put(old_node)
            }
          else
            priority_queue
          end
      end
    end

    @spec pop(t()) :: {Node.t(), t()} | :empty
    def pop(%NodePQ{map: map, queue: queue, stale: stale}) do
      case PriorityQueue.pop(queue) do
        {{nil, nil}, _} ->
          :empty

        {{_best_arrival, popped_node}, new_queue} ->
          new_priority_queue = %NodePQ{map: map, queue: new_queue, stale: stale}

          if MapSet.member?(stale, popped_node) do
            pop(new_priority_queue)
          else
            {popped_node, new_priority_queue}
          end
      end
    end
  end

  @doc """
  Find the best route from `&1` to `&2`, departing at `&3 = {:departure, t}`.
  Time is optional, default to now.

  Source and target can either be stop codes
  (the number printed on bus stop signs) or stop names.
  When querying with names, `TranslinkDb.Data.Static.stop_ids_by_name/1` is used
  to resolve the name into a list of matched stops.
  The result is the best route from/to any of the stops in the list.

  For example, `find("YVR", "SFU")` means finding the best route
  from any of

  - YVR-Airport Station @ Canada Line
  - YVR-Airport Station @ Platform 1
  - YVR @ Domestic Departures Level Three

  to any of

  - SFU Transit Exchange @ Bay 4
  - SFU Transportation Centre @ Bay 2
  - SFU Transit Exchange @ Bay 1
  - SFU Transportation Centre @ Bay 1
  - SFU Transit Exchange @ Bay 3
  - SFU Transit Exchange @ Bay 2

  See the doc for `TranslinkDb.Data.Static.stop_ids_by_name/1`.
  """
  def find(from, to, time \\ {:departure, Time.now()})

  # A naive datetime (no zone) is treated as Pacific wall-clock time.
  # The HTTP API sends this, since the API node has no time zone database.
  def find(from, to, {mode, %NaiveDateTime{} = naive}) do
    {:ok, utc} = DateTime.from_naive(naive, "Etc/UTC")
    {:ok, pacific} = DateTime.shift_zone(utc, "America/Vancouver")
    local = DateTime.to_naive(pacific)
    seconds = naive.hour * 3600 + local.minute * 60 + local.second
    find(from, to, {mode, Time.join(NaiveDateTime.to_date(local), seconds)})
  end

  def find(from, to, {:departure, departure}) do
    with {:ok, from_stop_ids} <- resolve_stop_id(from),
         {:ok, to_stop_ids} <- resolve_stop_id(to) do
      {date, seconds} = Time.split(departure)
      services = departure_services(date, seconds)
      find_departure(from_stop_ids, to_stop_ids, date, seconds, services)
    end
  end

  # Departure search anchored at `date`'s midnight. `seconds` may be negative
  # (previous day) or exceed 86400, and every service in `services` must carry
  # its day offset relative to `date`.
  defp find_departure(from_stop_ids, to_stop_ids, date, seconds, services) do
    current = %Node{
      stop_id: List.first(from_stop_ids),
      best_arrival: seconds,
      prev: nil
    }

    priority_queue =
      from_stop_ids
      |> Enum.map(&%Node{stop_id: &1, best_arrival: seconds, prev: nil})
      |> Enum.reduce(NodePQ.new(), &NodePQ.update/2)

    case search(current, priority_queue, to_stop_ids, services) do
      :no_path ->
        "No path"

      [] ->
        %{
          travel_time: "0s",
          route: [],
          arrival: date |> Time.join(seconds) |> Time.humanize()
        }

      edges ->
        departure = List.first(edges).from_departure
        arrival = List.last(edges).to_arrival

        edges =
          case departure - seconds do
            0 -> edges
            first_wait -> ["Wait #{Time.humanize(first_wait)}" | edges]
          end

        %{
          travel_time: Time.humanize(arrival - departure),
          arrival: date |> Time.join(arrival) |> Time.humanize(),
          itinerary: edges |> Enum.map(&Edge.display(&1, date))
        }
    end
  end

  # Arrive-by search: binary search over departure times for the latest one
  # whose earliest arrival is still on time. This works because leaving later
  # never gets you there earlier. Realtime updates are applied as of the
  # moment the query starts.

  # How far before the target arrival to look for departures.
  @arrival_window 3 * 3600
  # Stop narrowing once the latest departure is known to within this many seconds.
  @arrival_precision 60

  def find(from, to, {:arrival, arrival}) do
    with {:ok, from_stop_ids} <- resolve_stop_id(from),
         {:ok, to_stop_ids} <- resolve_stop_id(to) do
      # All times are seconds relative to the arrival date's midnight, so
      # departures may be negative (the previous day) for early-morning arrivals.
      {arrival_date, target} = Time.split(arrival)
      earliest_departure = target - @arrival_window
      service = services_between(arrival_date, earliest_departure, target)

      on_time? = fn departure ->
        case earliest_arrival(from_stop_ids, to_stop_ids, service, departure) do
          nil -> false
          arrival_seconds -> arrival_seconds <= target
        end
      end

      if on_time?.(earliest_departure) do
        leave_by_seconds = latest_departure(earliest_departure, target, on_time?)
        leave_by = Time.join(arrival_date, leave_by_seconds)

        # Reuse the departure search (same date anchor and services as the
        # binary search) to build the itinerary in the usual format.
        case find_departure(
               from_stop_ids,
               to_stop_ids,
               arrival_date,
               leave_by_seconds,
               service
             ) do
          result when is_map(result) -> Map.put(result, :leave_by, Time.humanize(leave_by))
          other -> other
        end
      else
        "No path arriving by #{Time.humanize(arrival)}"
      end
    end
  end

  # Trips running past midnight carry GTFS times >= 24:00 on the previous
  # service day. Those only matter for early-morning departures, and services
  # on the next day only matter late at night, so only fetch them then.
  @prev_day_until 5 * 3600
  @next_day_from 22 * 3600

  # Each service day comes with its offset from the date the search is anchored at.
  @type services :: [{Type.service_day(), Type.seconds()}]

  @spec departure_services(Date.t(), Type.seconds()) :: services()
  defp departure_services(date, seconds), do: services_between(date, seconds, seconds)

  # Services needed for departures anywhere in `[from_seconds, to_seconds]`,
  # relative to `date`'s midnight. `from_seconds` may be negative.
  # This reads realtime data once per date, then the search reuses it.
  @spec services_between(Date.t(), Type.seconds(), Type.seconds()) :: services()
  defp services_between(date, from_seconds, to_seconds) do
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

  # Earliest arrival (in seconds) at any of `to_stop_ids` when leaving at
  # `departure`, or nil if unreachable. Same search as the departure clause,
  # but returns raw seconds so the binary search can compare them.
  defp earliest_arrival(from_stop_ids, to_stop_ids, service, departure) do
    start_nodes =
      Enum.map(from_stop_ids, &%Node{stop_id: &1, best_arrival: departure, prev: nil})

    priority_queue = Enum.reduce(start_nodes, NodePQ.new(), &NodePQ.update/2)

    case search(List.first(start_nodes), priority_queue, to_stop_ids, service) do
      :no_path -> nil
      [] -> departure
      edges -> List.last(edges).to_arrival
    end
  end

  # `on_time` is known to arrive on time; `late` is the upper bound.
  # Narrow the gap until it is within @arrival_precision.
  defp latest_departure(on_time, late, _on_time?) when late - on_time <= @arrival_precision,
    do: on_time

  defp latest_departure(on_time, late, on_time?) do
    mid = Integer.floor_div(on_time + late, 2)

    if on_time?.(mid),
      do: latest_departure(mid, late, on_time?),
      else: latest_departure(on_time, mid, on_time?)
  end

  defp search(
         current = %Node{stop_id: stop_id, best_arrival: best_arrival},
         priority_queue,
         to_stop_ids,
         service
       ) do
    if stop_id in to_stop_ids do
      Node.construct_path(current)
    else
      stop_id
      |> edges(service, {:departure, best_arrival})
      |> Enum.map(
        &%Node{
          best_arrival: &1.to_arrival,
          stop_id: &1.to_stop_id,
          prev: %{node: current, edge: &1}
        }
      )
      |> Enum.reduce(priority_queue, &NodePQ.update/2)
      |> NodePQ.pop()
      |> then(
        &case &1 do
          {next, next_pq} -> search(next, next_pq, to_stop_ids, service)
          :empty -> :no_path
        end
      )
    end
  end

  @spec resolve_stop_id(integer() | String.t()) ::
          {:ok, [Type.stop_id()]} | {:error, String.t()}
  defp resolve_stop_id(code) when is_integer(code) do
    case Static.stop_id_by_code(code) do
      nil -> {:error, "Stop code #{code} does not exist"}
      stop_id -> {:ok, [stop_id]}
    end
  end

  defp resolve_stop_id(name) when is_binary(name) do
    case Static.stop_ids_by_name(name) do
      [] -> {:error, "Unknown stop name #{name}"}
      stop_ids -> {:ok, stop_ids}
    end
  end

  @spec edges(Type.stop_id(), services(), {:depature, Type.seconds()}) :: [Edge.t()]
  defp edges(stop_id, services, {:departure, seconds}) do
    ride_edges =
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

    walk_edges =
      stop_id
      |> Static.walk_edges()
      |> Enum.map(
        &%Edge{
          from_stop_id: &1.from_stop_id,
          to_stop_id: &1.to_stop_id,
          from_departure: seconds,
          to_arrival: seconds + &1.distance
        }
      )

    (ride_edges ++ walk_edges)
    |> Enum.group_by(& &1.to_stop_id)
    |> Map.new(fn {to_stop_id, rides} ->
      {to_stop_id,
       rides
       |> Enum.filter(&(&1.from_departure >= seconds))
       |> Enum.min_by(& &1.to_arrival, fn -> nil end)}
    end)
    |> Map.values()
    |> Enum.filter(&(&1 != nil))
  end
end
