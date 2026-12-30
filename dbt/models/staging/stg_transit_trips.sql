with source as (
    select
        nullif(trim(cast(trip_id as string)), '') as trip_id,
        safe_cast(trim(cast(service_date as string)) as date) as service_date,
        nullif(trim(cast(route_id as string)), '') as route_id,
        safe.parse_time('%H:%M', trim(cast(scheduled_departure as string))) as scheduled_departure,
        safe.parse_time('%H:%M', trim(cast(actual_departure as string))) as actual_departure,
        safe.parse_time('%H:%M', trim(cast(scheduled_arrival as string))) as scheduled_arrival,
        safe.parse_time('%H:%M', trim(cast(actual_arrival as string))) as actual_arrival,
        safe_cast(trim(cast(passenger_count as string)) as int64) as passenger_count,
        safe_cast(trim(cast(fare_amount as string)) as numeric) as fare_amount
    from {{ source('raw_transport', 'trips') }}
),
checked as (
    select
        *,
        coalesce(
            trip_id is not null
            and service_date is not null
            and route_id is not null
            and scheduled_departure is not null
            and actual_departure is not null
            and scheduled_arrival is not null
            and actual_arrival is not null
            and passenger_count >= 0
            and fare_amount >= 0,
            false
        ) as is_valid
    from source
),
ranked as (
    -- Rank valid and invalid rows separately so a bad row never hides a good one.
    -- Both models use the same ordering, so each source row lands in exactly one of them.
    select
        *,
        row_number() over (
            partition by trip_id, is_valid
            order by service_date desc, actual_arrival desc, actual_departure desc,
                scheduled_arrival desc, route_id, passenger_count desc, fare_amount desc
        ) as duplicate_rank
    from checked
),
with_delay as (
    select
        * except (is_valid, duplicate_rank),
        -- Nearest-day difference, valid for true delays within -12h to +12h.
        mod(time_diff(actual_arrival, scheduled_arrival, minute) + 2160, 1440) - 720 as arrival_delay_minutes
    from ranked
    where is_valid and duplicate_rank = 1
)
select
    *,
    arrival_delay_minutes <= 5 as on_time
from with_delay
