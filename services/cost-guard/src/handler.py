"""cost-guard: dipicu AWS Budgets (lewat SNS) saat biaya mendekati batas USD 1.

Mematikan event-service dan media-service (reserved concurrency 0) dan menutup semua route
API Gateway (throttle 0). Data di DynamoDB dan S3 tidak disentuh. Cara menyalakan lagi ada di README.
"""
import os
import boto3


def lambda_handler(event, context):
    lam, api = boto3.client("lambda"), boto3.client("apigatewayv2")
    for fn in os.environ["FUNCTIONS"].split(","):
        lam.put_function_concurrency(FunctionName=fn, ReservedConcurrentExecutions=0)
    api.update_stage(ApiId=os.environ["API_ID"], StageName="$default",
                     DefaultRouteSettings={"ThrottlingBurstLimit": 0, "ThrottlingRateLimit": 0})
    print("Eventory dimatikan: biaya mendekati batas USD 1")
    return {"stopped": os.environ["FUNCTIONS"].split(",")}
