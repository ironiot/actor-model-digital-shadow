defmodule TranslinkDb.Data.Type do
  @type stop_id :: integer()
  @type stop_code :: integer()
  @type seconds :: integer()
  @type trip_id :: integer()
  @type service_id :: integer()
  @type service :: [service_id()]
  @type stop_sequence :: integer()

  @type walk_edge :: %{
          from_stop_id: stop_id(),
          to_stop_id: stop_id(),
          distance: seconds()
        }

  # One stop of a trip, with whether a rider may get on or off there.
  # Statically, that's the pickup and dropoff flags.
  # Realtime additionally makes skipped stops neither.
  @type trip_stop :: %{
          stop_id: stop_id(),
          stop_sequence: stop_sequence(),
          arrival: seconds(),
          departure: seconds(),
          boardable: boolean(),
          alightable: boolean()
        }

  # As stored in static data: scheduled times, and no idea which date it's for.
  @type static_ride_edge :: %{
          from_stop_id: stop_id(),
          from_stop_sequence: stop_sequence(),
          from_departure: seconds(),
          to_stop_id: stop_id(),
          to_stop_sequence: stop_sequence(),
          to_arrival: seconds(),
          trip_id: trip_id()
        }

  # Static edge with realtime updates applied.
  # Times are delay-adjusted, relative to midnight of `date`.
  # A trip is identified by `{trip_id, date}`, not `trip_id` alone.
  @type ride_edge :: %{
          from_stop_id: stop_id(),
          from_stop_sequence: stop_sequence(),
          from_departure: seconds(),
          to_stop_id: stop_id(),
          to_stop_sequence: stop_sequence(),
          to_arrival: seconds(),
          trip_id: trip_id(),
          date: Date.t()
        }

  @type trips_cancelled? :: %{trip_id() => boolean()}

  @type stop_status :: %{
          skipped: boolean(),
          arrival_delay: seconds(),
          departure_delay: seconds()
        }
  @type stops_status :: %{
          trip_id() => %{stop_sequence() => stop_status()}
        }

  @type updates :: %{
          trip_id() => %{
            cancelled: boolean(),
            stops: %{stop_sequence() => stop_status()}
          }
        }

  # All realtime data of one date.
  # `reroutes` replaces the static edges of trips with skipped stops:
  # these trips' static edges must be discarded in favor of the edges here.
  @type realtime_day :: %{
          updates: updates(),
          reroutes: %{trip_id() => [static_ride_edge()]}
        }

  # Everything needed to get ride edges for one service date.
  # This is a snapshot, so a whole query sees consistent data.
  @type service_day :: %{
          date: Date.t(),
          service: service(),
          updates: updates(),
          reroutes: %{trip_id() => [static_ride_edge()]},
          reroutes_by_stop: %{stop_id() => [static_ride_edge()]}
        }

  # Each service day comes with its offset from the date the search is anchored at.
  @type services :: [{service_day(), seconds()}]
end
