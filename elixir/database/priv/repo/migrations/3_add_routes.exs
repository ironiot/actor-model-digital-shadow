defmodule TranslinkDb.Repo.Migrations.AddRoutes do
  use Ecto.Migration

  def change do
    create table(:route, primary_key: false) do
      add(:id, :integer, primary_key: true)
      add(:name, :string, null: false)
    end

    alter table(:trip) do
	  add(:route_id, references(:route, type: :integer), null: false)
	end
  end
end
