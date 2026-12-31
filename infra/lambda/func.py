"""One successful, empty POST counts one page view."""
import json
import logging
from pathlib import Path

import boto3
from botocore.config import Config
from botocore.exceptions import BotoCoreError, ClientError

settings = json.loads(Path(__file__).with_name("counter.json").read_text(encoding="utf-8"))

# An ambiguous timeout can follow a successful write. Never replay an increment.
db = boto3.client(
    "dynamodb",
    config=Config(
        connect_timeout=1,
        read_timeout=1,
        retries={"mode": "standard", "total_max_attempts": 1},
    ),
)


def response(status, payload):
    return {
        "statusCode": status,
        "headers": {
            "content-type": "application/json",
            "cache-control": "no-store",
            "x-content-type-options": "nosniff",
        },
        "body": json.dumps(payload),
    }


def lambda_handler(event, context):
    http = event.get("requestContext", {}).get("http", {})
    headers = event.get("headers") or {}
    if event.get("rawPath") != "/api/views":
        return response(404, {"error": "Not found"})
    if http.get("method") != "POST":
        return response(405, {"error": "POST required"})
    if headers.get("origin") != settings["origin"]:
        return response(403, {"error": "Forbidden"})
    if event.get("body") or event.get("rawQueryString") or event.get("queryStringParameters"):
        return response(400, {"error": "Empty request required"})

    try:
        update = db.update_item(
            TableName=settings["table"],
            Key={"id": {"S": "1"}},
            UpdateExpression="ADD #views :one",
            ExpressionAttributeNames={"#views": "views"},
            ExpressionAttributeValues={":one": {"N": "1"}},
            ReturnValues="UPDATED_NEW",
        )
        views = int(update["Attributes"]["views"]["N"])
    except (ClientError, BotoCoreError, KeyError, ValueError) as exc:
        # Do not log the event, credentials, or raw service error.
        logging.error("Counter update failed (%s)", type(exc).__name__)
        return response(503, {"error": "Counter unavailable"})
    return response(200, {"views": views})
