"""Five-minute guard for the optional iOS mirror. No authority to change the CDN or S3."""
import os
from datetime import datetime, timezone
from decimal import Decimal


def decision(cost, volume, requests):
    # Leave headroom for delayed billing, in-flight downloads and CloudFront metrics.
    if cost is not None and cost >= Decimal("4"):
        return "project_cost"
    if volume >= 1000 * 1024**3:
        return "shared_transfer"
    if requests >= 11_500_000:
        return "shared_requests"
    return None


def spend(api, now):
    # Do not carry last month's spend over the UTC boundary.
    history = api.describe_budget_performance_history(
        AccountId=os.environ["ACCOUNT"], BudgetName=os.environ["BUDGET"]
    )["BudgetPerformanceHistory"]
    for row in history.get("BudgetedAndActualAmountsList", []):
        period = row["TimePeriod"]
        if period["Start"] <= now < period["End"]:
            actual = row.get("ActualAmount", {})
            if actual.get("Unit") == "USD":
                return Decimal(actual["Amount"])
    return None


def traffic(api, now):
    start = datetime(now.year, now.month, 1, tzinfo=timezone.utc)
    ids = {os.environ["DISTRIBUTION"]}
    for page in api.get_paginator("list_metrics").paginate(
        Namespace="AWS/CloudFront", MetricName="BytesDownloaded"
    ):
        for metric in page["Metrics"]:
            dims = {v["Name"]: v["Value"] for v in metric["Dimensions"]}
            if dims.get("Region") == "Global" and dims.get("DistributionId"):
                ids.add(dims["DistributionId"])
    totals = [0, 0]
    for dist in ids:
        for i, name in enumerate(("BytesDownloaded", "Requests")):
            rows = api.get_metric_statistics(
                Namespace="AWS/CloudFront", MetricName=name,
                Dimensions=[dict(Name="Region", Value="Global"), dict(Name="DistributionId", Value=dist)],
                StartTime=start, EndTime=now, Period=86400, Statistics=["Sum"]
            )["Datapoints"]
            totals[i] += sum(int(row["Sum"]) for row in rows)
    return totals


def mark(kvs, arn, key, reason):
    etag = kvs.describe_key_value_store(KvsARN=arn)["ETag"]
    kvs.put_key(KvsARN=arn, Key=key, Value=reason, IfMatch=etag)


def handler(event, context):
    import boto3
    now = datetime.now(timezone.utc)
    stamp = now.strftime("%Y-%m")
    probe = event.get("probe") is True
    ssm = boto3.client("ssm")
    flag = os.environ["FLAG"]
    # Standard Parameter Store avoids a billable KVS control-plane read every five minutes.
    prior = ssm.get_parameter(Name=flag)["Parameter"]["Value"]
    if prior == stamp and not probe:
        return {"paused": True, "month": stamp}
    errors = []
    cost, volume, requests = None, 0, 0
    try:
        cost = spend(boto3.client("budgets", region_name="us-east-1"), now)
    except Exception as exc:
        errors.append("budget: " + str(exc)[:260])
    try:
        volume, requests = traffic(boto3.client("cloudwatch", region_name="us-east-1"), now)
    except Exception as exc:
        errors.append("metrics: " + str(exc)[:260])
    reason = decision(cost, volume, requests)
    result = dict(month=stamp, spendUSD=str(cost), bytes=volume, requests=requests,
                  trigger=reason, probe=probe, errors=errors)
    if reason or probe:
        # A manual integration probe can only write a key the live function never reads.
        key = ("probe-" if probe else "pause-") + stamp
        kvs = boto3.client("cloudfront-keyvaluestore", region_name="us-east-1")
        mark(kvs, os.environ["KVS_ARN"], key, "test" if probe else reason)
        if not probe:
            ssm.put_parameter(Name=flag, Type="String", Value=stamp, Overwrite=True)
    print(result)
    if errors and not reason:
        raise RuntimeError(str(errors))
    return result
