# Go collector


## Setup

Needs PostgreSQL with the TimescaleDB extension.

```
psql "$DATABASE_URL" -f schema.sql
```

## Run

```
export TRANSLINK_API_KEY=...
export DATABASE_URL=postgres:///translink_db
go run ./cmd/collector -record recordings
```

By default it polls trip updates every 2 minutes, the same as the Elixir
realtime fetcher (720 requests a day). `-positions` also polls vehicle
positions, which doubles the requests per poll; use `-interval 4m` or more
with it to stay under TransLink's 1000 requests per key per day.
`-record <dir>` saves every raw feed payload under `<dir>`.
