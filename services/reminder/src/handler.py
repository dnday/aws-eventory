"""Pengingat harian: dipanggil EventBridge Scheduler tiap pagi, kirim daftar acara besok ke SNS."""
import os
from datetime import datetime, timedelta, timezone

import boto3
from boto3.dynamodb.conditions import Key

table = boto3.resource("dynamodb").Table(os.environ["TABLE_NAME"])
sns = boto3.client("sns")
WIB = timezone(timedelta(hours=7))


def lambda_handler(event, context):
    besok = (datetime.now(WIB) + timedelta(days=1)).strftime("%Y-%m-%d")
    items = table.query(IndexName="byStatus",
                        KeyConditionExpression=Key("status").eq("PUBLISHED") & Key("startAt").begins_with(besok))["Items"]
    if items:
        baris = [f"- {i['title']} | {i['startAt'][11:16]} WIB | {i.get('venue', '-')}" for i in items]
        sns.publish(TopicArn=os.environ["TOPIC_ARN"], Subject=f"Eventory: {len(items)} acara besok ({besok})",
                    Message="Acara yang dimulai besok:\n" + "\n".join(baris))
    return {"date": besok, "count": len(items)}
