select service_date, route_id
from {{ ref('fct_route_service_daily') }}
group by service_date, route_id
having count(*) > 1
