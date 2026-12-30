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
reasoned as (
    select
        *,
        case
            when trip_id is null or service_date is null or route_id is null
              or scheduled_departure is null or actual_departure is null
              or scheduled_arrival is null or actual_arrival is null
              or passenger_count is null or fare_amount is null
                then 'required value missing or invalid'
            when passenger_count < 0 then 'passenger_count must be zero or greater'
            when fare_amount < 0 then 'fare_amount must be zero or greater'
            when duplicate_rank > 1 then 'duplicate trip_id'
        end as rejection_reason
    from ranked
)
select * except (is_valid, duplicate_rank)
from reasoned
where rejection_reason is not null
