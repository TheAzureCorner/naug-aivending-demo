import json
import os
import time
from datetime import datetime, timezone
from datetime import timedelta
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode
from urllib.request import Request, urlopen

from azure.core.exceptions import ResourceNotFoundError
from azure.data.tables import TableServiceClient
from azure.identity import DefaultAzureCredential

SUPPORTED_ARCHITECTURES = {"baseline", "ai"}


def _utc_now_iso() -> str:
    return datetime.now(timezone.utc).isoformat()


def _normalize(value: str | None) -> str:
    return (value or "").strip()


def _parse_github_datetime(value: str) -> datetime | None:
    normalized = _normalize(value)
    if not normalized:
        return None

    try:
        return datetime.fromisoformat(normalized.replace("Z", "+00:00"))
    except ValueError:
        return None


def _github_api_request(url: str, token: str, method: str = "GET", payload: dict | None = None) -> tuple[int, dict]:
    data = None
    if payload is not None:
        data = json.dumps(payload).encode("utf-8")

    request = Request(
        url,
        data=data,
        method=method,
        headers={
            "Accept": "application/vnd.github+json",
            "Authorization": f"Bearer {token}",
            "X-GitHub-Api-Version": "2022-11-28",
            "Content-Type": "application/json",
        },
    )

    try:
        with urlopen(request, timeout=30) as response:
            status_code = response.getcode()
            body = response.read().decode("utf-8", errors="replace")
            return status_code, json.loads(body) if body else {}
    except HTTPError as error:
        body = error.read().decode("utf-8", errors="replace")
        raise RuntimeError(f"GitHub API call failed with {error.code}: {body}") from error
    except URLError as error:
        raise RuntimeError(f"GitHub API call failed: {error.reason}") from error


def _find_dispatched_run(
    owner: str,
    repo: str,
    workflow_file: str,
    workflow_ref: str,
    token: str,
    dispatched_at: datetime,
) -> dict | None:
    timeout_seconds = int(_normalize(os.getenv("GITHUB_RUN_DISCOVERY_SECONDS")) or "20")
    poll_interval_seconds = int(_normalize(os.getenv("GITHUB_RUN_DISCOVERY_INTERVAL_SECONDS")) or "2")
    poll_interval_seconds = max(1, poll_interval_seconds)

    deadline = datetime.now(timezone.utc) + timedelta(seconds=max(1, timeout_seconds))

    query = urlencode(
        {
            "event": "workflow_dispatch",
            "branch": workflow_ref,
            "per_page": 10,
        }
    )

    runs_url = (
        f"https://api.github.com/repos/{owner}/{repo}/actions/workflows/{workflow_file}/runs"
        f"?{query}"
    )

    while datetime.now(timezone.utc) < deadline:
        _, runs_body = _github_api_request(url=runs_url, token=token)
        for run in runs_body.get("workflow_runs", []):
            created_at = _parse_github_datetime(run.get("created_at", ""))
            if created_at and created_at >= (dispatched_at - timedelta(seconds=5)):
                return {
                    "id": run.get("id"),
                    "url": run.get("html_url"),
                    "status": run.get("status"),
                    "conclusion": run.get("conclusion"),
                    "createdAtUtc": run.get("created_at"),
                }

        time.sleep(poll_interval_seconds)

    return None


def _to_architecture(architecture: str, scenario: str) -> tuple[str, list[dict]]:
    checks = []

    requested_architecture = _normalize(architecture).lower()
    requested_scenario = _normalize(scenario).lower()

    resolved = requested_architecture or requested_scenario

    checks.append(
        {
            "check": "architecture_resolved",
            "passed": bool(resolved),
            "detail": "Architecture resolved from request architecture/scenario.",
        }
    )

    checks.append(
        {
            "check": "architecture_supported",
            "passed": resolved in SUPPORTED_ARCHITECTURES,
            "detail": "Architecture must be one of: baseline, ai.",
        }
    )

    return resolved, checks


def _get_table_entity(partition_key: str, ticket_id: str) -> dict | None:
    account_name = _normalize(os.getenv("APPROVAL_STORAGE_ACCOUNT_NAME"))
    table_name = _normalize(os.getenv("APPROVAL_TABLE_NAME")) or "ApprovalTickets"

    if not account_name:
        raise ValueError("APPROVAL_STORAGE_ACCOUNT_NAME is not configured.")

    endpoint = f"https://{account_name}.table.core.windows.net"
    credential = DefaultAzureCredential(exclude_interactive_browser_credential=False)
    service = TableServiceClient(endpoint=endpoint, credential=credential)
    table_client = service.get_table_client(table_name)

    try:
        return table_client.get_entity(partition_key=partition_key, row_key=ticket_id)
    except ResourceNotFoundError:
        return None


def _dispatch_workflow(workflow_inputs: dict) -> dict:
    owner = _normalize(os.getenv("GITHUB_OWNER"))
    repo = _normalize(os.getenv("GITHUB_REPO"))
    workflow_file = _normalize(os.getenv("GITHUB_WORKFLOW_FILE")) or "deploy-application-landingzone.yml"
    workflow_ref = _normalize(os.getenv("GITHUB_WORKFLOW_REF")) or "main"
    token = _normalize(os.getenv("GITHUB_TOKEN"))

    if not owner or not repo:
        raise ValueError("GITHUB_OWNER and GITHUB_REPO must be configured.")
    if not token:
        raise ValueError("GITHUB_TOKEN must be configured.")

    api_url = f"https://api.github.com/repos/{owner}/{repo}/actions/workflows/{workflow_file}/dispatches"
    payload = {
        "ref": workflow_ref,
        "inputs": workflow_inputs,
    }

    dispatched_at = datetime.now(timezone.utc)
    status_code, _ = _github_api_request(url=api_url, token=token, method="POST", payload=payload)
    if status_code != 204:
        raise RuntimeError(f"Unexpected GitHub dispatch status code: {status_code}")

    run = _find_dispatched_run(
        owner=owner,
        repo=repo,
        workflow_file=workflow_file,
        workflow_ref=workflow_ref,
        token=token,
        dispatched_at=dispatched_at,
    )

    return {
        "accepted": True,
        "repository": f"{owner}/{repo}",
        "workflow": workflow_file,
        "ref": workflow_ref,
        "dispatchedAtUtc": _utc_now_iso(),
        "run": run,
    }


async def dispatch_landing_zone(
    ticket_id: str,
    partition_key: str,
    prefix: str,
    architecture: str = "",
    scenario: str = "",
    budget_amount: str = "",
    openai_location: str = "swedencentral",
    vnet_cidr: str = "10.20.0.0/16",
    workload_subnet_cidr: str = "10.20.1.0/24",
    private_endpoint_subnet_cidr: str = "10.20.2.0/24",
    firewall_private_ip: str = "10.10.0.4",
    create_adev_identity: str = "",
    create_new_subscription: str = "",
    subscription_display_name: str = "",
    subscription_alias_name: str = "",
    billing_scope: str = "",
) -> dict:
    correlation_id = f"corr-{int(datetime.now().timestamp())}"

    policy_checks = [
        {
            "check": "ticket_provided",
            "passed": bool(_normalize(ticket_id)),
            "detail": "Request must include ticketId.",
        },
        {
            "check": "partition_key_provided",
            "passed": bool(_normalize(partition_key)),
            "detail": "Request must include partitionKey.",
        },
        {
            "check": "prefix_provided",
            "passed": bool(_normalize(prefix)),
            "detail": "Request must include prefix.",
        },
    ]

    resolved_architecture, architecture_checks = _to_architecture(architecture=architecture, scenario=scenario)
    policy_checks.extend(architecture_checks)

    if any(not check["passed"] for check in policy_checks):
        return {
            "correlation_id": correlation_id,
            "timestamp_utc": _utc_now_iso(),
            "decision": "deny",
            "canDispatch": False,
            "architecture": resolved_architecture or "baseline",
            "workflow": _normalize(os.getenv("GITHUB_WORKFLOW_FILE")) or "deploy-application-landingzone.yml",
            "message": "Request denied. Required request fields are missing or invalid.",
            "ticket": {
                "partitionKey": partition_key,
                "ticketId": ticket_id,
            },
            "policy_checks": policy_checks,
        }

    try:
        ticket = _get_table_entity(partition_key=partition_key, ticket_id=ticket_id)
    except Exception as error:
        return {
            "correlation_id": correlation_id,
            "timestamp_utc": _utc_now_iso(),
            "decision": "deny",
            "canDispatch": False,
            "architecture": resolved_architecture,
            "workflow": _normalize(os.getenv("GITHUB_WORKFLOW_FILE")) or "deploy-application-landingzone.yml",
            "message": "Approval lookup failed.",
            "error": str(error),
            "ticket": {
                "partitionKey": partition_key,
                "ticketId": ticket_id,
            },
            "policy_checks": policy_checks,
        }

    policy_checks.append(
        {
            "check": "ticket_exists",
            "passed": ticket is not None,
            "detail": "Ticket must exist in approval table.",
        }
    )

    ticket_status = _normalize(ticket.get("Status") if ticket else "")
    ticket_scenario = _normalize(ticket.get("Scenario") if ticket else "").lower()

    policy_checks.append(
        {
            "check": "ticket_status_approved",
            "passed": ticket_status == "Approved",
            "detail": f"Ticket status is '{ticket_status or 'n/a'}'. Expected 'Approved'.",
        }
    )

    policy_checks.append(
        {
            "check": "scenario_matches",
            "passed": not ticket_scenario or ticket_scenario == resolved_architecture,
            "detail": f"Requested architecture '{resolved_architecture}' must match ticket scenario '{ticket_scenario or 'n/a'}'.",
        }
    )

    if any(not check["passed"] for check in policy_checks):
        return {
            "correlation_id": correlation_id,
            "timestamp_utc": _utc_now_iso(),
            "decision": "deny",
            "canDispatch": False,
            "architecture": resolved_architecture,
            "workflow": _normalize(os.getenv("GITHUB_WORKFLOW_FILE")) or "deploy-application-landingzone.yml",
            "message": "Request denied. Approval checks did not pass.",
            "ticket": {
                "partitionKey": partition_key,
                "ticketId": ticket_id,
                "status": ticket_status,
                "scenario": ticket_scenario,
                "approvedBy": ticket.get("ApprovedBy") if ticket else None,
                "approvedAtUtc": ticket.get("ApprovedAtUtc") if ticket else None,
            },
            "policy_checks": policy_checks,
        }

    workflow_inputs = {
        "architecture": resolved_architecture,
        "prefix": _normalize(prefix),
        "openai_location": _normalize(openai_location) or "swedencentral",
        "vnet_cidr": _normalize(vnet_cidr) or "10.20.0.0/16",
        "workload_subnet_cidr": _normalize(workload_subnet_cidr) or "10.20.1.0/24",
        "private_endpoint_subnet_cidr": _normalize(private_endpoint_subnet_cidr) or "10.20.2.0/24",
        "firewall_private_ip": _normalize(firewall_private_ip) or "10.10.0.4",
        "ticket_id": _normalize(ticket_id),
        "ticket_status": ticket_status,
        "ticket_partition_key": _normalize(partition_key),
        "ticket_scenario": ticket_scenario,
        "approved_by": _normalize(ticket.get("ApprovedBy") if ticket else ""),
        "approved_at_utc": _normalize(ticket.get("ApprovedAtUtc") if ticket else ""),
        "budget_amount": _normalize(budget_amount),
        "create_adev_identity": "true"
        if _normalize(create_adev_identity).lower() in {"true", "1", "yes"}
        or _normalize(create_new_subscription).lower() in {"true", "1", "yes"}
        else "false",
        "create_new_subscription": "true" if _normalize(create_new_subscription).lower() in {"true", "1", "yes"} else "false",
        "subscription_display_name": _normalize(subscription_display_name),
        "subscription_alias_name": _normalize(subscription_alias_name),
        "billing_scope": _normalize(billing_scope),
    }

    try:
        workflow_dispatch = _dispatch_workflow(workflow_inputs=workflow_inputs)
    except Exception as error:
        return {
            "correlation_id": correlation_id,
            "timestamp_utc": _utc_now_iso(),
            "decision": "deny",
            "canDispatch": False,
            "architecture": resolved_architecture,
            "workflow": _normalize(os.getenv("GITHUB_WORKFLOW_FILE")) or "deploy-application-landingzone.yml",
            "message": "Approval passed, but workflow dispatch failed.",
            "error": str(error),
            "ticket": {
                "partitionKey": partition_key,
                "ticketId": ticket_id,
                "status": ticket_status,
                "scenario": ticket_scenario,
            },
            "policy_checks": policy_checks,
            "workflow_inputs": workflow_inputs,
        }

    return {
        "correlation_id": correlation_id,
        "timestamp_utc": _utc_now_iso(),
        "decision": "approve",
        "canDispatch": True,
        "architecture": resolved_architecture,
        "workflow": workflow_dispatch["workflow"],
        "message": "Approval checks passed and deployment workflow dispatched.",
        "ticket": {
            "partitionKey": partition_key,
            "ticketId": ticket_id,
            "status": ticket_status,
            "scenario": ticket_scenario,
            "approvedBy": ticket.get("ApprovedBy") if ticket else None,
            "approvedAtUtc": ticket.get("ApprovedAtUtc") if ticket else None,
        },
        "policy_checks": policy_checks,
        "workflowDispatch": workflow_dispatch,
        "workflowInputs": workflow_inputs,
    }
