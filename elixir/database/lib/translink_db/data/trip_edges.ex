defmodule TranslinkDb.Data.TripEdges do
  @moduledoc """
  Turn the stops of one trip into ride edges.

  Normally an edge connects two consecutive stops, and riding through a stop
  is modeled by chaining edges at that stop. That only works when the stop is
  both boardable and alightable. Otherwise (a terminal that only allows
  dropoff, a skipped stop, ...) the bus still drives through,
  so an edge has to bridge over the stop.

  For every boardable stop, this emits an edge to each following alightable
  stop, until (and including) the first stop that is both boardable and
  alightable, because chaining takes over from there.
  If every stop is both, this is just consecutive pairs.
  """

  alias TranslinkDb.Data.Type

  @doc "`stops` must be ordered by stop sequence."
  @spec build(Type.trip_id(), [Type.trip_stop()]) :: [Type.static_ride_edge()]
  def build(trip_id, stops) do
    build(trip_id, stops, [])
  end

  defp build(_trip_id, [], acc), do: acc

  defp build(trip_id, [from | rest], acc) do
    acc = if from.boardable, do: edges_from(trip_id, from, rest, acc), else: acc
    build(trip_id, rest, acc)
  end

  defp edges_from(_trip_id, _from, [], acc), do: acc

  defp edges_from(trip_id, from, [to | rest], acc) do
    acc = if to.alightable, do: [edge(trip_id, from, to) | acc], else: acc

    if to.boardable and to.alightable do
      acc
    else
      edges_from(trip_id, from, rest, acc)
    end
  end

  defp edge(trip_id, from, to) do
    %{
      trip_id: trip_id,
      from_stop_id: from.stop_id,
      from_stop_sequence: from.stop_sequence,
      from_departure: from.departure,
      to_stop_id: to.stop_id,
      to_stop_sequence: to.stop_sequence,
      to_arrival: to.arrival
    }
  end
end
