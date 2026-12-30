CREATE SCHEMA IF NOT EXISTS `YOUR_GCP_PROJECT.transport_raw`
OPTIONS(location = 'US');

-- Every column is read as STRING; the dbt staging models do the typing.
CREATE OR REPLACE EXTERNAL TABLE `YOUR_GCP_PROJECT.transport_raw.trips` (
  trip_id STRING,
  service_date STRING,
  route_id STRING,
  scheduled_departure STRING,
  actual_departure STRING,
  scheduled_arrival STRING,
  actual_arrival STRING,
  passenger_count STRING,
  fare_amount STRING
)
OPTIONS (
  format = 'CSV',
  uris = ['gs://YOUR_BUCKET/transit/raw/*.csv'],
  skip_leading_rows = 1
);
