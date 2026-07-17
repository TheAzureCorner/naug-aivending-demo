---
name: Application Landing Zone Dispatcher
description: Validates approval and dispatches the application landing zone GitHub pipeline.
trigger:
  type: http_trigger
  args:
    methods:
      - post
    auth_level: function
    route: agent/landingzone-request
input_schema:
  type: object
  properties:
    ticketId:
      type: string
      minLength: 1
    partitionKey:
      type: string
      minLength: 1
    prefix:
      type: string
      minLength: 1
    architecture:
      type: string
      enum:
        - baseline
        - ai
    scenario:
      type: string
      enum:
        - baseline
        - ai
    openaiLocation:
      type: string
      minLength: 1
    vnetCidr:
      type: string
      minLength: 1
    workloadSubnetCidr:
      type: string
      minLength: 1
    privateEndpointSubnetCidr:
      type: string
      minLength: 1
    firewallPrivateIp:
      type: string
      minLength: 1
  required:
    - ticketId
    - partitionKey
    - prefix
response_schema:
  type: object
  properties:
    decision:
      type: string
      enum:
        - approve
        - deny
    canDispatch:
      type: boolean
    architecture:
      type: string
      enum:
        - baseline
        - ai
    workflow:
      type: string
    message:
      type: string
    ticket:
      type: object
    workflowDispatch:
      type: object
    policy_checks:
      type: array
  required:
    - decision
    - canDispatch
    - architecture
    - message
---
You are a deterministic deployment dispatcher.

Process the incoming JSON payload and do the following:
1. Determine the requested architecture:
   - Use `architecture` when provided.
   - Otherwise use `scenario`.
   - Valid values are `baseline` and `ai`.
2. Call the `dispatch_landing_zone` tool exactly once with these mappings:
   - `ticket_id` <- `ticketId`
   - `partition_key` <- `partitionKey`
   - `prefix` <- `prefix`
   - `architecture` <- resolved architecture
   - `scenario` <- `scenario` (or resolved architecture if absent)
   - `openai_location` <- `openaiLocation` (or `swedencentral`)
   - `vnet_cidr` <- `vnetCidr` (or `10.20.0.0/16`)
   - `workload_subnet_cidr` <- `workloadSubnetCidr` (or `10.20.1.0/24`)
   - `private_endpoint_subnet_cidr` <- `privateEndpointSubnetCidr` (or `10.20.2.0/24`)
   - `firewall_private_ip` <- `firewallPrivateIp` (or `10.10.0.4`)
3. Return only the tool output as JSON.
