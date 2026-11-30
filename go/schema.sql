CREATE EXTENSION IF NOT EXISTS timescaledb;

-- One row per vehicle report
CREATE TABLE IF NOT EXISTS vehicle_positions (
    time        timestamptz      NOT NULL,
    vehicle_id  text             NOT NULL,
    route_id    text,
    trip_id     text,
    lat         double precision NOT NULL,
    lon         double precision NOT NULL,
    bearing     real,
    speed       real,
    UNIQUE (vehicle_id, time)
);
SELECT create_hypertable('vehicle_positions', 'time',
    chunk_time_interval => INTERVAL '1 day', if_not_exists => TRUE);

-- Predicted delays per trip and stop
CREATE TABLE IF NOT EXISTS stop_delays (
    time            timestamptz NOT NULL,
    trip_id         text        NOT NULL,
    route_id        text,
    stop_id         text        NOT NULL,
    stop_sequence   int,
    arrival_delay   int
    departure_delay int
);
SELECT create_hypertable('stop_delays', 'time',
    chunk_time_interval => INTERVAL '1 day', if_not_exists => TRUE);
CREATE INDEX IF NOT EXISTS stop_delays_trip_stop_time
    ON stop_delays (trip_id, stop_id, time DESC);

-- Compress chunks older than 7 days
ALTER TABLE vehicle_positions SET (timescaledb.compress,
    timescaledb.compress_segmentby = 'vehicle_id');
SELECT add_compression_policy('vehicle_positions', INTERVAL '7 days', if_not_exists => TRUE);

ALTER TABLE stop_delays SET (timescaledb.compress,
    timescaledb.compress_segmentby = 'route_id');
SELECT add_compression_policy('stop_delays', INTERVAL '7 days', if_not_exists => TRUE);

-- Hourly average predicted delay per route
CREATE MATERIALIZED VIEW IF NOT EXISTS route_delay_hourly
WITH (timescaledb.continuous) AS
SELECT time_bucket('1 hour', time) AS bucket,
       route_id,
       avg(arrival_delay) AS avg_predicted_delay,
       count(*)           AS n
FROM stop_delays
GROUP BY bucket, route_id
WITH NO DATA;
SELECT add_continuous_aggregate_policy('route_delay_hourly',
    start_offset      => INTERVAL '3 hours',
    end_offset        => INTERVAL '1 hour',
    schedule_interval => INTERVAL '30 minutes',
    if_not_exists     => TRUE);
