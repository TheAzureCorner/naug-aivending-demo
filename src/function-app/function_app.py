import asyncio
import json

import azure.functions as func

from tools.dispatch_landing_zone import dispatch_landing_zone

app = func.FunctionApp(http_auth_level=func.AuthLevel.FUNCTION)


@app.route(route="agent/landingzone-request", methods=["POST"])
def landingzone_request(req: func.HttpRequest) -> func.HttpResponse:
	try:
		body = req.get_json()
	except ValueError:
		return func.HttpResponse(
			json.dumps({"error": "Request body must be valid JSON."}),
			status_code=400,
			mimetype="application/json",
		)

	architecture = (body.get("architecture") or "").strip().lower()
	scenario = (body.get("scenario") or "").strip().lower()

	result = asyncio.run(
		dispatch_landing_zone(
			ticket_id=(body.get("ticketId") or "").strip(),
			partition_key=(body.get("partitionKey") or "").strip(),
			prefix=(body.get("prefix") or "").strip(),
			architecture=architecture,
			scenario=scenario,
				budget_amount=(body.get("budget") or body.get("budgetAmount") or "").strip(),
			openai_location=(body.get("openaiLocation") or "swedencentral").strip(),
			vnet_cidr=(body.get("vnetCidr") or "10.20.0.0/16").strip(),
			workload_subnet_cidr=(body.get("workloadSubnetCidr") or "10.20.1.0/24").strip(),
			private_endpoint_subnet_cidr=(body.get("privateEndpointSubnetCidr") or "10.20.2.0/24").strip(),
			firewall_private_ip=(body.get("firewallPrivateIp") or "10.10.0.4").strip(),
		)
	)

	return func.HttpResponse(
		json.dumps(result),
		status_code=200,
		mimetype="application/json",
	)
