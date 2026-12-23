"""Publish and stage a Build ID, check a saved Terraform plan, and follow the Cloud Run rollout.

Source env.sh first. It puts the pinned tools on PATH and exports the connection settings.
"""

import argparse
from datetime import datetime, timedelta, timezone
import json
import os
from pathlib import Path
import re
import shlex
import subprocess
from tempfile import NamedTemporaryFile
import time


ROOT = Path(__file__).resolve().parent
SETTINGS = ROOT / "terraform.tfvars.json"
IMAGE_DIGEST = re.compile(r".+@sha256:[0-9a-f]{64}")
POLL_SECONDS = 3
HEARTBEAT_SECONDS = 15
CLI_ATTEMPTS = 4


def command_output(*command):
    completed = subprocess.run(command, cwd=ROOT, text=True, stdin=subprocess.DEVNULL, capture_output=True)
    if completed.returncode:
        raise SystemExit(f"{' '.join(command[:4])} failed:\n{completed.stderr.strip()}")
    return completed.stdout


def temporal(*arguments):
    """Return a Temporal CLI command's JSON output, retrying brief connection failures."""
    command = ("temporal", *arguments, "--output", "json", "--command-timeout", "20s")
    for attempt in range(1, CLI_ATTEMPTS + 1):
        completed = subprocess.run(command, cwd=ROOT, text=True, stdin=subprocess.DEVNULL, capture_output=True)
        if completed.returncode == 0:
            return json.loads(completed.stdout)
        error = completed.stderr.strip()
        if "unauthorized" in error.lower():
            raise SystemExit("Temporal rejected the API key in this shell. Run: source env.sh")
        if attempt < CLI_ATTEMPTS:
            time.sleep(2)
    raise SystemExit(f"temporal {' '.join(arguments[:3])} failed:\n{error}")


def deployed_names():
    outputs = json.loads(command_output("terraform", "output", "-json"))
    if "schedule_id" not in outputs:
        raise SystemExit("Terraform state has no demo stack. Start at step 1 in README.md.")
    return outputs["deployment_name"]["value"], outputs["schedule_id"]["value"]


def log(message):
    print(f"{datetime.now(timezone.utc):%H:%M:%SZ}  {message}", flush=True)


def parse_time(value):
    # Python 3.9 can't parse nanoseconds or a Z suffix.
    return datetime.strptime(value[:19], "%Y-%m-%dT%H:%M:%S").replace(tzinfo=timezone.utc)


def short_digest(image):
    return image.rsplit("@", 1)[-1][:19]


# Publishing, staging, and plan checks


def published_image(repository, build_id):
    """Return the image digest behind a Build ID's tag, or None if the tag doesn't exist."""
    lookup = subprocess.run(
        ("gcloud", "artifacts", "docker", "images", "describe", f"{repository}:{build_id}",
         "--format=value(image_summary.fully_qualified_digest)", "--quiet"),
        text=True, stdin=subprocess.DEVNULL, capture_output=True,
    )
    image = lookup.stdout.strip()
    if lookup.returncode and "Image not found" in lookup.stderr:
        return None
    if lookup.returncode or not IMAGE_DIGEST.fullmatch(image):
        raise SystemExit(f"Couldn't look up {repository}:{build_id} in Artifact Registry.\n{lookup.stderr.strip()}")
    return image


def image_repository(settings):
    return next(iter(settings["worker_images"].values())).split("@", 1)[0]


def publish(build_id, message):
    """Build and push the Worker image, unless the Build ID is already published."""
    repository = image_repository(json.loads(SETTINGS.read_text()))
    image = published_image(repository, build_id)
    if image:
        print(f"{build_id} is already published as {short_digest(image)}. Nothing to build.")
        return
    worker = ROOT.parent.parent / "worker"
    command = ("docker", "buildx", "build", "--platform", "linux/amd64", "--push",
               "--build-arg", f"RELEASE_MESSAGE={message}",
               "-f", str(worker / "Dockerfile.cloud-run"), "-t", f"{repository}:{build_id}", str(worker))
    print(shlex.join(command), flush=True)
    if subprocess.run(command, stdin=subprocess.DEVNULL).returncode:
        raise SystemExit(f"The {build_id} image wasn't published.")


def registered_builds():
    state = command_output("terraform", "state", "pull").strip()
    return {
        instance["attributes"]["build_id"]
        for resource in (json.loads(state)["resources"] if state else [])
        if resource["type"] == "temporalns_worker_deployment_version"
        for instance in resource["instances"]
    }


def stage(build_id, only):
    """Record a Build ID's image digest in terraform.tfvars.json and select it as Current."""
    settings = json.loads(SETTINGS.read_text())
    recorded = settings["worker_images"]
    previous_build_id = settings["current_build_id"]
    published = published_image(image_repository(settings), build_id)
    if not published:
        raise SystemExit(f"{build_id} isn't published yet. Publish it first.")
    image = recorded.get(build_id, "")
    if not IMAGE_DIGEST.fullmatch(image):
        image = published
    elif image != published:
        print(f"Note: the {build_id} tag in Artifact Registry now points at {short_digest(published)}.\n"
              f"      {build_id} stays on the recorded image. Publish a new Build ID to ship a different one.")

    if only:
        others = registered_builds() - {build_id}
        if others:
            raise SystemExit(f"Terraform still manages {', '.join(sorted(others))}. Tear the demo down before starting over.")
        settings["worker_images"] = {build_id: image}
    else:
        recorded[build_id] = image
    settings["current_build_id"] = build_id

    with NamedTemporaryFile(mode="w", dir=ROOT, delete=False) as staged:
        json.dump(settings, staged, indent=2)
        staged.write("\n")
    Path(staged.name).replace(SETTINGS)

    for name, digest in settings["worker_images"].items():
        print(f"  {name:<10} {short_digest(digest)}")
    print(f"  current_build_id: {previous_build_id} -> {build_id}")


def check_plan(plan_file):
    """Summarize a saved plan. Reject one that changes nothing, deletes anything, or edits a deployed build's image."""
    plan = json.loads(command_output("terraform", "show", "-json", plan_file))
    problems = []
    counts = {"create": 0, "update": 0, "delete": 0}
    for resource in plan.get("resource_changes", []):
        address, change = resource["address"], resource["change"]
        actions = [action for action in change["actions"] if action in counts]
        for action in actions:
            counts[action] += 1
        if "delete" in actions:
            problems.append(f"{address} would be deleted.")
        if resource["type"] == "google_cloud_run_v2_worker_pool" and actions == ["update"]:
            before, after = (change[side]["template"][0]["containers"][0]["image"] for side in ("before", "after"))
            if before != after:
                problems.append(f"{address} would switch to a different image. A Build ID keeps one image.")
        if resource["type"] == "temporalns_worker_deployment_current" and actions:
            before = (change["before"] or {}).get("build_id") or "none"
            print(f"  route   Current: {before} -> {change['after']['build_id'] if change['after'] else 'none'}")
        elif actions:
            print(f"  {'/'.join(actions):<7} {address}")
        elif resource["type"] == "temporalns_worker_deployment_version":
            print(f"  keep    {address}")
    print(f"  {counts['create']} to create, {counts['update']} to update, {counts['delete']} to delete")
    if not any(counts.values()):
        problems.append("The plan changes nothing. Stage the new Build ID, then plan again.")
    if problems:
        raise SystemExit("Don't apply this plan.\n  " + "\n  ".join(problems))
    print(f"Ready to apply {plan_file}.")


# Rollout progress


def current_build(deployment):
    details = temporal("worker", "deployment", "describe", "--name", deployment)
    return details["routingConfig"]["currentVersionBuildID"] or "none"


def version_status(deployment, build_id):
    if build_id == current_build(deployment):
        return "current"
    details = temporal("worker", "deployment", "describe-version",
                       "--deployment-name", deployment, "--build-id", build_id)
    drainage = (details.get("drainageInfo") or {}).get("drainageStatus")
    return drainage if drainage in ("draining", "drained") else "never been Current"


def describe_schedule(schedule_id):
    """Return whether the Schedule is paused and its five latest runs, oldest first."""
    details = temporal("schedule", "describe", "--schedule-id", schedule_id)
    actions = sorted(details["info"].get("recentActions") or [], key=lambda action: action["actualTime"])
    paused = bool((details["schedule"].get("state") or {}).get("paused"))
    return paused, [action["startWorkflowResult"] for action in actions[-5:]]


def describe_run(run):
    details = temporal("workflow", "describe", "--workflow-id", run["workflowId"], "--run-id", run["runId"])
    info = details["workflowExecutionInfo"]
    version = (info.get("versioningInfo") or {}).get("deploymentVersion") or {}
    return {
        "id": run["workflowId"],
        "status": info["status"].removeprefix("WORKFLOW_EXECUTION_STATUS_").lower(),
        "started": parse_time(info["startTime"]),
        "build_id": version.get("buildId"),
        "result": details.get("result") or {},
    }


def print_result(run):
    print(f"\n  {'Workflow':<16} {run['id']}")
    for field in ("BuildID", "Message", "SubmittedAt", "WorkerStartedAt", "FinishedAt"):
        print(f"  {field:<16} {run['result'].get(field)}")


def wait_run(build_id, timeout):
    """Follow scheduled runs until one completes on a Build ID.

    Runs that had already finished are skipped, unless they started in the last few seconds.
    """
    deployment, schedule_id = deployed_names()
    log(f"Routing: Current is {current_build(deployment)}. Waiting for a completed Workflow on {build_id}.")
    deadline = time.monotonic() + timeout
    earliest_start = datetime.now(timezone.utc) - timedelta(seconds=10)
    closed, last_message, last_logged = set(), None, 0.0

    while time.monotonic() < deadline:
        paused, runs = describe_schedule(schedule_id)
        message = "the Schedule is paused. Trigger or unpause it to start a run" if paused else "waiting for the Schedule's next run"
        detail = ""
        for scheduled in runs:
            if scheduled["runId"] in closed:
                continue
            run = describe_run(scheduled)
            if run["status"] == "running":
                if run["build_id"]:
                    message, detail = f"{run['id']}: running on {run['build_id']}", ""
                else:
                    waited = int((datetime.now(timezone.utc) - run["started"]).total_seconds())
                    message, detail = f"{run['id']}: started, waiting for a Worker", f" ({waited}s)"
                continue
            closed.add(scheduled["runId"])
            if run["started"] < earliest_start and last_message is None:
                continue
            if run["status"] != "completed":
                raise SystemExit(f"{run['id']} closed as {run['status']} on {run['build_id']}.")
            log(f"{run['id']}: completed on {run['build_id']}")
            if run["build_id"] == build_id:
                print_result(run)
                return
        if message != last_message or time.monotonic() - last_logged >= HEARTBEAT_SECONDS:
            log(message + detail)
            last_message, last_logged = message, time.monotonic()
        time.sleep(POLL_SECONDS)
    raise SystemExit(f"No scheduled Workflow completed on {build_id} within {timeout}s. Read the Worker logs, then run this again.")


def wait_drained(build_id, timeout):
    """Follow an earlier Build ID until Temporal reports it drained."""
    deployment, _ = deployed_names()
    query = f"TemporalWorkerDeploymentVersion='{deployment}:{build_id}' AND ExecutionStatus='Running'"
    deadline = time.monotonic() + timeout
    last_message, last_logged = None, 0.0
    while time.monotonic() < deadline:
        status = version_status(deployment, build_id)
        if status == "current":
            raise SystemExit(f"{build_id} is still Current. Apply the upgrade first.")
        if status not in ("draining", "drained"):
            raise SystemExit(f"{build_id} has {status}, so it has nothing to drain.")
        # The CLI omits count when it is zero.
        open_workflows = temporal("workflow", "count", "--query", query).get("count", 0)
        message = f"{build_id}: {status}, open Workflows pinned to it: {open_workflows}"
        if message != last_message or time.monotonic() - last_logged >= HEARTBEAT_SECONDS * 2:
            log(message)
            last_message, last_logged = message, time.monotonic()
        if status == "drained":
            return
        time.sleep(POLL_SECONDS)
    raise SystemExit(f"{build_id} hasn't drained within {timeout}s. Run this again to keep waiting.")


def status():
    """Print routing, each version's status, the Schedule, and recent results."""
    deployment, schedule_id = deployed_names()
    details = temporal("worker", "deployment", "describe", "--name", deployment)
    print(f"Routing      Current is {details['routingConfig']['currentVersionBuildID'] or 'none'}")
    for summary in sorted(details["versionSummaries"], key=lambda summary: summary["createTime"]):
        print(f"  {summary['BuildID']:<10} {version_status(deployment, summary['BuildID'])}")
    paused, runs = describe_schedule(schedule_id)
    print(f"Schedule     {'paused' if paused else 'running'}")
    print("Recent scheduled Workflows")
    for run in map(describe_run, runs):
        result = run["result"]
        print(f"  {run['started']:%H:%M:%SZ}  {run['status']:<10} {run['build_id'] or 'no Worker yet':<14} {result.get('Message', '')}")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("status", help="show routing, versions, the Schedule, and recent results")
    publish_parser = commands.add_parser("publish", help="build and push a Worker image, unless it's already published")
    publish_parser.add_argument("build_id")
    publish_parser.add_argument("--message", required=True, help="message the build returns from its Workflows")
    stage_parser = commands.add_parser("stage", help="record a published image and select it as Current")
    stage_parser.add_argument("build_id")
    stage_parser.add_argument("--only", action="store_true", help="drop other builds, to start the demo over")
    commands.add_parser("check-plan", help="reject a saved plan that is empty or destructive").add_argument("plan_file")
    for name, seconds, description in (
        ("wait-run", 300, "wait for a scheduled Workflow to complete on a build"),
        ("wait-drained", 1200, "wait for an earlier build to drain"),
    ):
        wait_parser = commands.add_parser(name, help=description)
        wait_parser.add_argument("build_id")
        wait_parser.add_argument("--timeout", type=int, default=seconds, metavar="SECONDS")
    arguments = parser.parse_args()

    if arguments.command in ("status", "wait-run", "wait-drained") and not os.environ.get("TEMPORAL_ADDRESS"):
        raise SystemExit("This terminal isn't set up. Run: source env.sh")
    if arguments.command == "status":
        status()
    elif arguments.command == "publish":
        publish(arguments.build_id, arguments.message)
    elif arguments.command == "stage":
        stage(arguments.build_id, arguments.only)
    elif arguments.command == "check-plan":
        check_plan(arguments.plan_file)
    elif arguments.command == "wait-run":
        wait_run(arguments.build_id, arguments.timeout)
    else:
        wait_drained(arguments.build_id, arguments.timeout)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        raise SystemExit("\nStopped watching. Nothing was changed.") from None
