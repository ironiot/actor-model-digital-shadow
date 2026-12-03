defmodule TranslinkDb.Importer.Trip do
  alias TranslinkDb.Util.Batch
  alias TranslinkDb.Importer.{CSV, Parser}
  alias TranslinkDb.Schema.{Trip, Route}

  @spec import_data(map()) :: :ok
  def import_data(feed) do
    IO.puts("\nImporting trips")

    routes =
      feed
      |> Map.fetch!("routes.txt")
      |> CSV.stream("routes.txt")
      |> Enum.reduce([], fn row, routes ->
		case route_attrs(row) do
		  {:ok, attrs} ->
			[attrs | routes]

		  {:error, message} ->
			IO.puts("Discarding row: #{message}")
			routes
		end
	  end)

    trips =
      feed
      |> Map.fetch!("trips.txt")
      |> CSV.stream("trips.txt")
      |> Enum.reduce([], fn row, trips ->
        case trip_attrs(row) do
          {:ok, attrs} ->
            [attrs | trips]

          {:error, message} ->
            IO.puts("Discarding row: #{message}")
            trips
        end
      end)
      |> Enum.reverse()

    Batch.insert_all(Route, routes)
    Batch.insert_all(Trip, trips)
  end

  defp route_attrs(row) do
    with {:ok, id} <- Parser.integer(row, "route_id"),
         {:ok, sname} <- Parser.string(row, "route_short_name"),
         {:ok, lname} <- Parser.string(row, "route_long_name") do
      {:ok,
       %{
         id: id,
         name: if(sname != "", do: sname, else: lname)
       }}
    end
  end

  defp trip_attrs(row) do
    with {:ok, id} <- Parser.integer(row, "trip_id"),
         {:ok, route_id} <- Parser.integer(row, "route_id"),
         {:ok, headsign} <- Parser.string(row, "trip_headsign"),
         {:ok, service_id} <- Parser.integer(row, "service_id") do
      {:ok,
       %{
         id: id,
         route_id: route_id,
         headsign: headsign,
         service_id: service_id
       }}
    end
  end
end
