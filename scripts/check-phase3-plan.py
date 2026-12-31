"""Read a first-cutover Terraform plan from stdin. Never print plan contents."""
import json
import sys


def require(condition, message):
    if not condition:
        raise SystemExit("Stop review. " + message)


def review(plan):
    require(plan.get("complete") and plan.get("applyable") and not plan.get("errored"),
            "Expected a complete plan.")
    require(plan["variables"]["cloudfront_stage"]["value"] == "free",
            "Keep the current CloudFront plan.")
    changes = {r["address"]: r["change"] for r in plan["resource_changes"]
               if r["mode"] == "managed"}
    bucket = "tg-resume-challenge"
    function = "cloud-resume-api"
    policy = "aws_s3_bucket_policy.website"
    block = "aws_s3_bucket_public_access_block.website"
    url = "aws_lambda_function_url.legacy"
    public = "aws_lambda_permission.legacy_url_public"
    ddb = "aws_iam_role_policy_attachment.legacy_dynamodb"
    expected = {policy: (["update"], bucket), block: (["update"], bucket),
                url: (["update"], function), public: (["delete"], None),
                ddb: (["delete"], None)}
    actual = {key: (c["actions"], (c.get("importing") or {}).get("id"))
              for key, c in changes.items() if c["actions"] != ["no-op"] or c.get("importing")}
    require(actual == expected, "Unexpected actions or missing imports. Inspect the full plan.")
    require(all(not changes[k].get("after_unknown") for k in expected),
            "Unresolved security settings.")
    dist = changes["aws_cloudfront_distribution.website"]["after"]
    require(dist["enabled"] and dist["aliases"] == ["resume.greeneteck.com"] and
            dist["web_acl_id"] and len(dist["origin"]) == 2 and
            all(o["origin_access_control_id"] for o in dist["origin"]),
            "Check CloudFront, WAF and signed origins.")
    origin = "arn:aws:s3:::" + bucket
    required = [{"Sid": "AllowCloudFrontServicePrincipal", "Effect": "Allow",
                 "Principal": {"Service": "cloudfront.amazonaws.com"},
                 "Action": "s3:GetObject",
                 "Resource": [origin + "/index.html", origin + "/releases/*"],
                 "Condition": {"StringEquals": {"AWS:SourceArn": dist["arn"]}}}]
    require(json.loads(changes[policy]["after"]["policy"])["Statement"] == required,
            "Unexpected bucket permissions.")
    require(all(changes[block]["after"][k] is True for k in
                ("block_public_acls", "ignore_public_acls", "block_public_policy",
                 "restrict_public_buckets")), "Incomplete public access block.")
    endpoint = changes[url]["after"]
    require(endpoint["function_name"] == function and endpoint["authorization_type"] == "AWS_IAM"
            and not endpoint["cors"] and endpoint["function_url"] == changes[url]["before"]["function_url"],
            "Expected in-place IAM protection of the legacy URL.")
    grant = changes[public]["before"]
    require(grant["function_name"].split(":")[-1] == function and
            grant["statement_id"] == "FunctionURLAllowPublicAccess" and
            grant["principal"] == "*" and grant["action"] == "lambda:InvokeFunctionUrl",
            "Unexpected Lambda grant.")
    role = changes[ddb]["before"]
    require(role["role"] == "cloud-resume-api-role-agcu4psv" and
            role["policy_arn"] == "arn:aws:iam::aws:policy/AmazonDynamoDBFullAccess",
            "Unexpected role attachment.")


if __name__ == "__main__":
    review(json.load(sys.stdin))
    print("Phase 3 scope verified. Three imports, three in-place updates, two grant removals.")
