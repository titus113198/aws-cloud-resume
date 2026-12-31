"""Local only. Moto handles DynamoDB and the threaded test uses a synchronized fake."""
import importlib.util
import json
import os
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Lock
from unittest.mock import patch

from botocore.exceptions import ClientError, ReadTimeoutError
from moto import mock_aws

ORIGIN = "https://resume.greeneteck.com"
EVENT = {
    "requestContext": {"http": {"method": "POST"}},
    "rawPath": "/api/views",
    "headers": {"origin": ORIGIN},
    "rawQueryString": "",
}
KEY = {"id": {"S": "1"}}
TABLE = "test-counter"


class CounterTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.enterClassContext(patch.dict(os.environ, {
            "AWS_DEFAULT_REGION": "us-east-1", "AWS_EC2_METADATA_DISABLED": "true",
        }))
        cls.enterClassContext(mock_aws())
        package = Path(cls.enterClassContext(TemporaryDirectory()))
        handler = package / "func.py"
        handler.write_bytes((Path(__file__).resolve().parents[1] / "infra/lambda/func.py").read_bytes())
        (package / "counter.json").write_text(json.dumps({"origin": ORIGIN, "table": TABLE}))
        spec = importlib.util.spec_from_file_location("counter", handler)
        cls.fn = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(cls.fn)
        cls.fn.db.create_table(
            TableName=TABLE, BillingMode="PAY_PER_REQUEST",
            AttributeDefinitions=[{"AttributeName": "id", "AttributeType": "S"}],
            KeySchema=[{"AttributeName": "id", "KeyType": "HASH"}],
        )

    def call(self, event=EVENT, status=200):
        response = self.fn.lambda_handler(event, None)
        self.assertEqual(response["statusCode"], status)
        self.assertEqual(response["headers"]["cache-control"], "no-store")
        return json.loads(response["body"])

    def test_existing_total_and_other_fields_survive(self):
        self.fn.db.put_item(TableName=TABLE, Item={
            **KEY, "views": {"N": "900"}, "label": {"S": "keep"},
        })
        self.assertEqual(self.call(), {"views": 901})
        item = self.fn.db.get_item(TableName=TABLE, Key=KEY)["Item"]
        self.assertEqual(item["label"]["S"], "keep")
        self.assertEqual(item["views"]["N"], "901")

    def test_first_visit(self):
        self.fn.db.delete_item(TableName=TABLE, Key=KEY)
        self.assertEqual(self.call(), {"views": 1})
        self.assertEqual(self.call(), {"views": 2})

    def test_invalid_requests_never_write(self):
        with patch.object(self.fn.db, "update_item") as write:
            for change, status in [
                ({"rawPath": "/"}, 404),
                ({"requestContext": {"http": {"method": "GET"}}}, 405),
                ({"headers": {}}, 403),
                ({"headers": {"origin": "https://example.org"}}, 403),
                ({"body": "anything"}, 400),
                ({"rawQueryString": "x=1"}, 400),
                ({"queryStringParameters": {"x": "1"}}, 400),
            ]:
                self.call({**EVENT, **change}, status)
            write.assert_not_called()

    def test_service_failure_has_no_retry_or_sensitive_response(self):
        self.assertEqual(self.fn.db.meta.config.retries["total_max_attempts"], 1)
        for failure in (ReadTimeoutError(endpoint_url="private"),
                        ClientError({"Error": {"Code": "ProvisionedThroughputExceededException",
                                               "Message": "private"}}, "UpdateItem")):
            with patch.object(self.fn.db, "update_item", side_effect=failure) as write:
                with self.assertLogs(level="ERROR") as logs:
                    self.assertEqual(self.call(status=503), {"error": "Counter unavailable"})
                write.assert_called_once()
                self.assertNotIn("private", str(logs.output))

    def test_concurrent_invocations_send_one_atomic_add_each(self):
        # Moto is not a concurrency model. Serialize only the simulated atomic
        # DynamoDB operation while running independent Lambda invocations.
        lock = Lock()
        total = 500

        def add(**params):
            nonlocal total
            self.assertEqual(params, {
                "TableName": TABLE, "Key": KEY,
                "UpdateExpression": "ADD #views :one",
                "ExpressionAttributeNames": {"#views": "views"},
                "ExpressionAttributeValues": {":one": {"N": "1"}},
                "ReturnValues": "UPDATED_NEW",
            })
            with lock:
                total += 1
                return {"Attributes": {"views": {"N": str(total)}}}

        with patch.object(self.fn.db, "update_item", side_effect=add) as write:
            with ThreadPoolExecutor(max_workers=16) as pool:
                totals = list(pool.map(lambda _: self.call()["views"], range(100)))
        self.assertEqual(sorted(totals), list(range(501, 601)))
        self.assertEqual(write.call_count, 100)


if __name__ == "__main__":
    unittest.main()
