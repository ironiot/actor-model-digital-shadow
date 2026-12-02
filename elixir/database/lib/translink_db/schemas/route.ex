defmodule TranslinkDb.Schema.Route do
  use Ecto.Schema

  @primary_key {:id, :integer, autogenerate: false}

  schema "route" do
    field(:name, :string)

    has_many(:trips, TranslinkDb.Schema.Trip)
  end
end
