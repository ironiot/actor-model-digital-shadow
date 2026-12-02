defmodule TranslinkDb.Schema.Trip do
  use Ecto.Schema

  @primary_key {:id, :integer, autogenerate: false}
  @foreign_key_type :integer

  schema "trip" do
    field(:headsign, :string)
    field(:service_id, :integer)

    belongs_to(:route, TranslinkDb.Schema.Route)

    has_many(:stop_times, TranslinkDb.Schema.StopTime)

    has_many(:outgoing_trip_transfers, TranslinkDb.Schema.TripTransfer,
      foreign_key: :from_trip_id
    )

    has_many(:incoming_trip_transfers, TranslinkDb.Schema.TripTransfer, foreign_key: :to_trip_id)
  end
end
