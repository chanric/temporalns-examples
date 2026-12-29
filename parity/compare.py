"""Compare the resources in a Terraform plan with those in a Pulumi preview.

Usage: python3 parity/compare.py <terraform show -json plan> <pulumi preview --json | pulumi stack export>

Use pulumi preview --json for a stack that isn't deployed yet. Its steps omit
unchanged resources, so use pulumi stack export for a deployed stack.

Each resource is reduced to its Terraform type, such as aws_iam_role. The check
fails when one tool manages a type, or a count of a type, that the other doesn't.
"""

import collections
import json
import re
import sys

# Pulumi module names can differ from the corresponding Terraform resource types.
TERRAFORM_TYPES = {
    "aws:s3/bucketObjectv2:BucketObjectv2": "aws_s3_object",
    "aws:bedrock/agentcoreAgentRuntime:AgentcoreAgentRuntime": "aws_bedrockagentcore_agent_runtime",
    "aws:bedrock/agentcoreAgentRuntimeEndpoint:AgentcoreAgentRuntimeEndpoint": "aws_bedrockagentcore_agent_runtime_endpoint",
    "gcp:cloudrunv2/workerPool:WorkerPool": "google_cloud_run_v2_worker_pool",
    "gcp:projects/iAMMember:IAMMember": "google_project_iam_member",
    "gcp:secretmanager/secretIamMember:SecretIamMember": "google_secret_manager_secret_iam_member",
    "gcp:serviceaccount/account:Account": "google_service_account",
    "gcp:serviceaccount/iAMMember:IAMMember": "google_service_account_iam_member",
}


def terraform_types(plan):
    return collections.Counter(
        change["type"]
        for change in plan.get("resource_changes", [])
        if change.get("mode") == "managed" and change.get("change", {}).get("actions") != ["delete"]
    )


def pulumi_token_to_terraform_type(token):
    """Map a bridged token like aws:iam/rolePolicy:RolePolicy to aws_iam_role_policy."""
    if token in TERRAFORM_TYPES:
        return TERRAFORM_TYPES[token]
    package, module_path, _ = token.split(":")
    module, _, member = module_path.partition("/")
    snake = re.sub(r"(?<!^)(?=[A-Z])", "_", member).lower()
    if module == "index":
        # random:index/randomUuid -> random_uuid, temporalns:index/schedule -> temporalns_schedule
        return snake if snake.startswith(f"{package}_") else f"{package}_{snake}"
    return f"{package}_{module}_{snake}"


def pulumi_urns(document):
    if "deployment" in document:
        return [resource["urn"] for resource in document["deployment"].get("resources", [])]
    return [step["urn"] for step in document.get("steps", []) if step.get("op") != "delete"]


def pulumi_types(document):
    counts = collections.Counter()
    for urn in pulumi_urns(document):
        token = urn.split("::")[2].split("$")[-1]
        package = token.split(":")[0]
        # Skip the stack, provider instances, and this project's own components.
        if package in ("pulumi", "temporalns-examples"):
            continue
        counts[pulumi_token_to_terraform_type(token)] += 1
    return counts


def main(terraform_plan_path, pulumi_preview_path):
    with open(terraform_plan_path) as f:
        terraform = terraform_types(json.load(f))
    with open(pulumi_preview_path) as f:
        pulumi = pulumi_types(json.load(f))

    differences = []
    for resource_type in sorted(set(terraform) | set(pulumi)):
        if terraform[resource_type] != pulumi[resource_type]:
            differences.append(f"  {resource_type}: terraform={terraform[resource_type]} pulumi={pulumi[resource_type]}")

    if differences:
        print("Resource types differ:")
        print("\n".join(differences))
        return 1
    print(f"Parity OK: {sum(terraform.values())} resources across {len(terraform)} types.")
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    sys.exit(main(sys.argv[1], sys.argv[2]))
