"""Run the Lambda walkthrough or verify a deployed AgentCore Worker."""

import argparse
from base64 import b64decode
from datetime import datetime
import json
import os
from pathlib import Path
import shlex
import subprocess
from tempfile import NamedTemporaryFile
import time


REPO_ROOT = Path(__file__).resolve().parent


def run(command, environment, cwd, *, capture=False):
    return subprocess.run(
        command, cwd=cwd, env=environment, text=True, check=True,
        stdout=subprocess.PIPE if capture else None,
    ).stdout


def wait_for(description, read, timeout=120):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        result = read()
        if result is not None:
            return result
        time.sleep(3)
    raise SystemExit(f"Timed out waiting for {description}.")


class Terraform:
    plan_file = "demo.tfplan"
    destroy_plan_file = "demo-destroy.tfplan"

    def __init__(self, environment, example):
        self.root = REPO_ROOT / "terraform" / example
        self.release_file = self.root / "release.auto.tfvars.json"
        self.environment = environment
        self.command = tuple(shlex.split(environment.get("TERRAFORM", "terraform")))

    def run(self, *arguments, capture=False):
        return run((*self.command, *arguments), self.environment, self.root, capture=capture)

    def settings(self):
        return json.loads((self.root / "terraform.tfvars.json").read_text())

    def outputs(self):
        return {name: output["value"] for name, output in json.loads(self.run("output", "-json", capture=True)).items()}

    def save_release(self, build_id, retained):
        release = {"build_id": build_id, "retained_lambda_versions": retained}
        with NamedTemporaryFile(mode="w", dir=self.root, delete=False) as temporary:
            json.dump(release, temporary, indent=2)
            temporary.write("\n")
        Path(temporary.name).replace(self.release_file)

    def plan(self):
        self.run("init", "-input=false")
        self.run("plan", "-input=false", f"-out={self.plan_file}")

    def apply(self):
        saved_plan = json.loads(self.run("show", "-json", self.plan_file, capture=True))
        changes = saved_plan.get("resource_changes", [])
        deletes = [change["address"] for change in changes if "delete" in change["change"]["actions"]]
        if deletes:
            raise SystemExit(f"The demo plan would delete or replace {', '.join(deletes)}.")
        for resource in changes:
            change = resource["change"]
            if resource["type"] != "temporalns_worker_deployment_version" or change["actions"] != ["update"]:
                continue
            previous = change["before"]["scaling_group"]["lambda_function_arn"]
            planned = (change["after"].get("scaling_group") or {}).get("lambda_function_arn")
            if previous != planned:
                raise SystemExit("The Lambda ARN would change for an existing Build ID. Select a new ID with the release stage.")
        self.run("apply", "-input=false", self.plan_file)

    def check_clean(self):
        self.run("plan", "-detailed-exitcode", "-input=false")

    def destroy_plan(self):
        self.run("plan", "-destroy", "-input=false", f"-out={self.destroy_plan_file}")

    def destroy(self):
        self.run("apply", "-input=false", self.destroy_plan_file)


class Pulumi:
    def __init__(self, environment, example):
        self.root = REPO_ROOT / "pulumi" / example
        self.project = f"temporalns-{example}"
        self.environment = environment
        self.command = tuple(shlex.split(environment.get("PULUMI", "pulumi")))
        # Compare with the live resources, as terraform plan does.
        self.refresh = ("--refresh",) if example == "aws-agentcore-full" else ()

    def run(self, *arguments, capture=False):
        return run((*self.command, *arguments), self.environment, self.root, capture=capture)

    def settings(self):
        config = json.loads(self.run("config", "--json", capture=True))
        value = lambda key: config.get(f"{self.project}:{key}", {}).get("value")
        return {
            "aws_region": value("awsRegion") or "us-west-2",
            "temporal_address": value("temporalAddress"),
            "temporal_namespace": value("temporalNamespace"),
            "temporal_api_key_secret_arn": value("temporalApiKeySecretArn"),
        }

    def outputs(self):
        return json.loads(self.run("stack", "output", "--json", capture=True))

    def save_release(self, build_id, retained):
        self.run("config", "set", "buildId", build_id)
        self.run("config", "set", "--plaintext", "retainedLambdaVersions", json.dumps(retained))

    def plan(self):
        self.run("preview", "--diff")

    def apply(self):
        preview = json.loads(self.run("preview", "--json", capture=True))
        steps = preview.get("steps", [])
        deletes = [step["urn"] for step in steps if step["op"] in ("delete", "replace", "delete-replaced")]
        if deletes:
            raise SystemExit(f"The demo preview would delete or replace {', '.join(deletes)}.")
        for step in steps:
            if step["op"] != "update" or "::temporalns:index/workerDeploymentVersion:" not in step["urn"]:
                continue
            previous = step["oldState"]["inputs"]["scalingGroup"]["lambdaFunctionArn"]
            planned = step["newState"]["inputs"]["scalingGroup"]["lambdaFunctionArn"]
            if previous != planned:
                raise SystemExit("The Lambda ARN would change for an existing Build ID. Select a new ID with the release stage.")
        self.run("up", "--yes", "--skip-preview")

    def check_clean(self):
        self.run("preview", *self.refresh, "--expect-no-changes")

    def destroy_plan(self):
        self.run("destroy", "--preview-only")

    def destroy(self):
        self.run("destroy", "--yes")


def configure(tool):
    settings = tool.settings()
    environment = tool.environment
    environment.update(
        TEMPORAL_ADDRESS=settings["temporal_address"],
        TEMPORAL_NAMESPACE=settings["temporal_namespace"],
    )
    aws = ("aws", "--region", settings.get("aws_region", "us-west-2"), "--no-cli-pager")
    # Without an operator key, the demo relies on the Worker key for management calls too.
    if settings.get("temporal_api_key_secret_arn") and not environment.get("TEMPORAL_API_KEY"):
        secret = json.loads(run(
            (*aws, "secretsmanager", "get-secret-value",
             "--secret-id", settings["temporal_api_key_secret_arn"],
             "--query", "SecretString", "--output", "text"),
            environment, REPO_ROOT, capture=True,
        ))
        environment["TEMPORAL_API_KEY"] = secret["apiKey"]
    return aws


# Preserve published Lambda ARNs before selecting a new build for the same function.
def select_release(tool, build_id):
    outputs = tool.outputs()
    deployed = outputs.get("worker_deployment") or {}
    retained = dict(outputs.get("worker_versions") or {})
    if deployed:
        retained.setdefault(deployed["build_id"], deployed["lambda_function_arn"])
    if build_id in retained and build_id != deployed.get("build_id"):
        raise SystemExit(f"Build ID {build_id} is already registered to {retained[build_id]}. Pick a new Build ID.")
    retained.pop(build_id, None)
    tool.save_release(build_id, retained)
    print(f"Selected Build ID {build_id}. Retained releases: {', '.join(sorted(retained)) or 'none'}.")


def temporal_json(environment, *arguments):
    return json.loads(run(("temporal", *arguments, "--output", "json"), environment, REPO_ROOT, capture=True))


def route(environment, worker):
    name, build_id = worker["deployment_name"], worker["build_id"]
    deployment = temporal_json(environment, "worker", "deployment", "describe", "--name", name)
    if deployment["routingConfig"]["currentVersionBuildID"] != build_id:
        raise SystemExit(f"Run the plan and apply stages for {name} to set {build_id} as Current.")
    print(f"Current Temporal Worker Build ID for {name} is {build_id}.")


def schedule_runs(environment, schedule_id):
    schedule = temporal_json(environment, "schedule", "describe", "--schedule-id", schedule_id)
    actions = sorted(schedule["info"].get("recentActions", []), key=lambda action: action["actualTime"])
    return [action["startWorkflowResult"] for action in actions]


def trigger(environment, schedule_id):
    # A paused Schedule still accepts manual triggers. Match the new run by ID.
    previous = {execution["runId"] for execution in schedule_runs(environment, schedule_id)}
    run(("temporal", "schedule", "trigger", "--schedule-id", schedule_id), environment, REPO_ROOT)

    def new_run():
        return next(
            (execution for execution in schedule_runs(environment, schedule_id) if execution["runId"] not in previous),
            None,
        )

    execution = wait_for("the Schedule to start a new Workflow", new_run)
    print(f"Schedule {schedule_id} started {execution['workflowId']} (run {execution['runId']}).")
    return execution


def drain(environment, worker, build_id, timeout=900):
    """Print a version's drainage status and running pinned Workflows until Temporal reports it drained."""
    name = worker["deployment_name"]
    if build_id == worker["build_id"]:
        raise SystemExit(f"Build ID {build_id} is Current. Pick an earlier Build ID.")
    query = f"TemporalWorkerDeploymentVersion='{name}:{build_id}' AND ExecutionStatus='Running'"
    deadline = time.monotonic() + timeout
    last = None
    while time.monotonic() < deadline:
        try:
            info = temporal_json(environment, "worker", "deployment", "describe-version",
                                 "--deployment-name", name, "--build-id", build_id)
            running = run(("temporal", "workflow", "count", "--query", query), environment, REPO_ROOT, capture=True).strip()
        except subprocess.CalledProcessError:
            time.sleep(15)
            continue
        status = info["drainageInfo"]["drainageStatus"] or "not draining"
        line = f"Build ID {build_id}: {status}, running pinned Workflows {running.removeprefix('Total: ')}"
        if line != last:
            print(f"{datetime.now():%H:%M:%S} {line}", flush=True)
            last = line
        if "drained" in status.lower():
            return
        time.sleep(15)
    raise SystemExit(f"Timed out waiting for Build ID {build_id} to drain.")


def verify(environment, aws, worker, execution):
    workflow_id, run_id = execution["workflowId"], execution["runId"]

    def completed_history():
        history = temporal_json(
            environment, "workflow", "show", "--workflow-id", workflow_id,
            "--run-id", run_id, "--no-json-shorthand-payloads",
        )["events"]
        status = history[-1]["eventType"]
        if status == "EVENT_TYPE_WORKFLOW_EXECUTION_COMPLETED":
            return history
        if status in (
            "EVENT_TYPE_WORKFLOW_EXECUTION_FAILED", "EVENT_TYPE_WORKFLOW_EXECUTION_CANCELED",
            "EVENT_TYPE_WORKFLOW_EXECUTION_TERMINATED", "EVENT_TYPE_WORKFLOW_EXECUTION_TIMED_OUT",
        ):
            raise SystemExit(f"Workflow {workflow_id} closed with {status}.")
        return None

    history = wait_for(f"Workflow {workflow_id} to complete", completed_history)
    print(f"Workflow {workflow_id} completed at {history[-1]['eventTime']}.", flush=True)
    completion = history[-1]["workflowExecutionCompletedEventAttributes"]
    payloads = completion.get("result", {}).get("payloads", [])
    result = json.loads(b64decode(payloads[0]["data"])) if payloads else {}
    if "endpoint_arn" in worker:
        if result.get("BuildID") != worker["build_id"]:
            raise SystemExit(f"Unexpected AgentCore Worker build: {result.get('BuildID')}.")
        # Check the build on each task, including the one that resumed after the timer fired.
        tasks = [
            event["workflowTaskCompletedEventAttributes"] for event in history
            if "workflowTaskCompletedEventAttributes" in event
        ]
        if not tasks:
            raise SystemExit("No completed Workflow Tasks in the AgentCore Workflow history.")
        for task in tasks:
            version = task.get("deploymentVersion", {})
            if (version.get("deploymentName") != worker["deployment_name"]
                    or version.get("buildId") != worker["build_id"]):
                raise SystemExit(f"Unexpected Workflow Task deployment version: {version}.")
        print(f"Verified {len(tasks)} Workflow Tasks on {worker['deployment_name']}:{worker['build_id']}.", flush=True)
        return
    if "Message" in result:
        print(f"Workflow result: {result['Message']} (Build ID {result['BuildID']}).", flush=True)

    log_group = f"/aws/lambda/{worker['deployment_name']}"
    # All Lambda versions share a log group. Match both the version and Workflow run ID.
    lambda_version = worker["lambda_function_arn"].rsplit(":", 1)[-1]
    started_at = datetime.fromisoformat(history[0]["eventTime"].replace("Z", "+00:00"))

    def invocation_log():
        logs = json.loads(run(
            (*aws, "logs", "filter-log-events", "--log-group-name", log_group,
             "--start-time", str(int(started_at.timestamp() * 1000)),
             "--filter-pattern", json.dumps(run_id), "--output", "json"),
            environment, REPO_ROOT, capture=True,
        ))
        return next(
            (event for event in logs["events"] if f"[{lambda_version}]" in event["logStreamName"]),
            None,
        )

    log = wait_for(f"the Lambda invocation for Workflow run {run_id}", invocation_log)
    print(f"Lambda invocation verified in {log_group}, stream {log['logStreamName']}.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "stage",
        choices=("agentcore", "release", "plan", "apply", "route", "trigger", "verify", "drain", "all", "destroy-plan", "destroy"),
    )
    parser.add_argument("--tool", choices=("terraform", "pulumi"), default="terraform",
                        help="Use Terraform or the selected Pulumi stack.")
    parser.add_argument("--build-id", help="Build ID to select with release, or the earlier Build ID to watch with drain.")
    arguments = parser.parse_args()
    stage = arguments.stage
    if (stage in ("release", "drain")) != bool(arguments.build_id and arguments.build_id.strip()):
        parser.error("Use --build-id with the release and drain stages.")
    os.umask(0o077)
    example = "aws-agentcore-full" if stage == "agentcore" else "aws-lambda"
    tool = (Terraform if arguments.tool == "terraform" else Pulumi)(dict(os.environ), example)
    if stage == "release":
        select_release(tool, arguments.build_id)
        return
    aws = configure(tool)
    environment = tool.environment
    if stage == "destroy-plan":
        tool.destroy_plan()
        return
    if stage == "destroy":
        tool.destroy()
        return
    if stage in ("plan", "all"):
        tool.plan()
    if stage in ("apply", "all"):
        tool.apply()
    if stage == "plan":
        return

    outputs = tool.outputs()
    worker, schedule_id = outputs["worker_deployment"], outputs["schedule_id"]
    print(f"Schedule: {schedule_id} | Task Queue: {worker['task_queue']}", flush=True)
    if stage == "agentcore":
        route(environment, worker)
        execution = trigger(environment, schedule_id)
        verify(environment, aws, worker, execution)
        tool.check_clean()
        return
    if stage in ("apply", "all"):
        print(f"Lambda: {worker['lambda_function_arn']} | Build ID: {worker['build_id']}", flush=True)
    if stage in ("route", "all"):
        route(environment, worker)
    if stage in ("trigger", "all"):
        execution = trigger(environment, schedule_id)
    if stage == "verify":
        runs = schedule_runs(environment, schedule_id)
        if not runs:
            raise SystemExit("Trigger the demo Schedule before running verification.")
        execution = runs[-1]
    if stage in ("verify", "all"):
        verify(environment, aws, worker, execution)
    if stage == "drain":
        drain(environment, worker, arguments.build_id)
    if stage == "all":
        tool.check_clean()


if __name__ == "__main__":
    main()
