"""Pengingat hanya mengirim acara PUBLISHED yang mulai besok. Jalankan: pytest services"""
import importlib.util
import os
from datetime import datetime, timedelta, timezone

import boto3
from moto import mock_aws

SRC = os.path.join(os.path.dirname(__file__), "..", "src", "handler.py")


@mock_aws
def test_sends_only_tomorrow_published(monkeypatch):
    monkeypatch.setenv("AWS_DEFAULT_REGION", "us-east-1")
    monkeypatch.setenv("TABLE_NAME", "events")
    ddb = boto3.resource("dynamodb")
    t = ddb.create_table(TableName="events", BillingMode="PAY_PER_REQUEST",
                         KeySchema=[{"AttributeName": "eventId", "KeyType": "HASH"}],
                         AttributeDefinitions=[{"AttributeName": n, "AttributeType": "S"} for n in ("eventId", "status", "startAt")],
                         GlobalSecondaryIndexes=[{"IndexName": "byStatus", "Projection": {"ProjectionType": "ALL"},
                                                  "KeySchema": [{"AttributeName": "status", "KeyType": "HASH"},
                                                                {"AttributeName": "startAt", "KeyType": "RANGE"}]}])
    besok = (datetime.now(timezone(timedelta(hours=7))) + timedelta(days=1)).strftime("%Y-%m-%d")
    t.put_item(Item={"eventId": "1", "status": "PUBLISHED", "startAt": besok + "T09:00", "title": "Besok", "venue": "Aula"})
    t.put_item(Item={"eventId": "2", "status": "DRAFT", "startAt": besok + "T10:00", "title": "Draf"})
    t.put_item(Item={"eventId": "3", "status": "PUBLISHED", "startAt": "2099-01-01T10:00", "title": "Nanti"})
    monkeypatch.setenv("TOPIC_ARN", boto3.client("sns").create_topic(Name="alerts")["TopicArn"])
    spec = importlib.util.spec_from_file_location("reminder", SRC)
    h = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(h)
    assert h.lambda_handler({}, None) == {"date": besok, "count": 1}
