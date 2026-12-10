"""cost-guard harus mematikan semua Lambda yang terdaftar dan menutup API. Jalankan: pytest services"""
import importlib.util
import os
from unittest import mock

SRC = os.path.join(os.path.dirname(__file__), "..", "src", "handler.py")


def test_stops_functions_and_api():
    calls = []
    fake = mock.Mock()
    fake.put_function_concurrency.side_effect = lambda **kw: calls.append(("lambda", kw))
    fake.update_stage.side_effect = lambda **kw: calls.append(("api", kw))
    with mock.patch.dict(os.environ, {"FUNCTIONS": "eventory-event-service,eventory-media-service", "API_ID": "abc123"}), \
            mock.patch("boto3.client", return_value=fake):
        spec = importlib.util.spec_from_file_location("cost_guard", SRC)
        h = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(h)
        h.lambda_handler({"Records": []}, None)
    assert ("lambda", {"FunctionName": "eventory-event-service", "ReservedConcurrentExecutions": 0}) in calls
    assert ("lambda", {"FunctionName": "eventory-media-service", "ReservedConcurrentExecutions": 0}) in calls
    api = [kw for kind, kw in calls if kind == "api"][0]
    assert api["ApiId"] == "abc123" and api["DefaultRouteSettings"]["ThrottlingRateLimit"] == 0
