import asyncio
import importlib.util
import os
import sys
import types
import unittest
from pathlib import Path
from unittest.mock import patch


def load_dispatch_module():
    azure = types.ModuleType("azure")
    core = types.ModuleType("azure.core")
    exceptions = types.ModuleType("azure.core.exceptions")
    exceptions.ResourceNotFoundError = type("ResourceNotFoundError", (Exception,), {})
    data = types.ModuleType("azure.data")
    tables = types.ModuleType("azure.data.tables")
    tables.TableServiceClient = object
    identity = types.ModuleType("azure.identity")
    identity.DefaultAzureCredential = object
    modules = {
        "azure": azure,
        "azure.core": core,
        "azure.core.exceptions": exceptions,
        "azure.data": data,
        "azure.data.tables": tables,
        "azure.identity": identity,
    }
    module_path = Path(__file__).resolve().parents[1] / "src/function-app/tools/dispatch_landing_zone.py"
    spec = importlib.util.spec_from_file_location("landing_zone_dispatch", module_path)
    module = importlib.util.module_from_spec(spec)
    with patch.dict(sys.modules, modules):
        spec.loader.exec_module(module)
    return module


dispatch = load_dispatch_module()


class ApprovalTests(unittest.TestCase):
    def request(self, ticket, architecture="ai"):
        with patch.object(dispatch, "_get_table_entity", return_value=ticket), patch.object(
            dispatch, "_dispatch_workflow", return_value={"workflow": "deploy.yml"}
        ) as send:
            result = asyncio.run(dispatch.dispatch_landing_zone(
                ticket_id="INC-1", partition_key="demo", prefix="demo", architecture=architecture
            ))
        return result, send

    def test_approved_matching_scenario_dispatches(self):
        result, send = self.request({"Status": "Approved", "Scenario": "ai"})
        self.assertEqual(result["decision"], "approve")
        send.assert_called_once()

    def test_missing_or_mismatched_scenario_is_denied(self):
        for scenario in ("", "baseline"):
            with self.subTest(scenario=scenario):
                result, send = self.request({"Status": "Approved", "Scenario": scenario})
                self.assertEqual(result["decision"], "deny")
                send.assert_not_called()

    def test_nonapproved_or_missing_ticket_is_denied(self):
        for ticket in (None, {"Status": "Pending", "Scenario": "ai"}, {"Status": "Denied", "Scenario": "ai"}):
            with self.subTest(ticket=ticket):
                result, send = self.request(ticket)
                self.assertEqual(result["decision"], "deny")
                send.assert_not_called()

    def test_accepted_dispatch_does_not_guess_a_run(self):
        environment = {"GITHUB_OWNER": "owner", "GITHUB_REPO": "repo", "GITHUB_TOKEN": "token"}
        with patch.dict(os.environ, environment), patch.object(
            dispatch, "_github_api_request", return_value=(204, {})
        ) as request:
            result = dispatch._dispatch_workflow({"prefix": "demo"})
        self.assertTrue(result["accepted"])
        self.assertIsNone(result["run"])
        request.assert_called_once()


if __name__ == "__main__":
    unittest.main()