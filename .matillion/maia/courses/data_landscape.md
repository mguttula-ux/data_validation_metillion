## maia_sample_service_performance
This fact table records operational metrics for each service across different environments, capturing request volumes, errors, and response times at regular intervals.
Columns: record_id, service_id, environment_id, timestamp, request_count, error_count, latency_ms

## maia_sample_service
This dimension table provides reference data about each microservice, including its tier classification, owning team, and associated costs.
Columns: service_id, service_name, service_tier, owner_team, cost_per_month

## maia_sample_environment
This dimension table provides reference data about deployment environments, including their geographic regions, resource capacity, and service level agreements.
Columns: environment_id, environment_name, region, capacity_units, sla_uptime_percentage

## Data Relationships
maia_sample_service_performance.service_id → maia_sample_service.service_id
maia_sample_service_performance.environment_id → maia_sample_environment.environment_id

## Use Cases
As a Data Engineer, you can use these tables to monitor service health and performance across your infrastructure. Query maia_sample_service_performance to analyze error rates, latency trends, and request volumes by joining with maia_sample_service and maia_sample_environment to correlate performance metrics with service tiers, owning teams, regions, and SLA commitments. This enables you to identify performance bottlenecks, track cost efficiency by service tier, and validate whether services are meeting their defined uptime targets across different deployment environments.