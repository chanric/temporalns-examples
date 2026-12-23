"""Publish and stage a Build ID, check a Pulumi preview, and follow the Cloud Run rollout.

Source env.sh first. It puts the pinned tools on PATH and exports the connection settings.
"""

import argparse
import importlib.util
import json
import os
from pathlib import Path
import shlex
import subprocess


ROOT = Path(__file__).resolve().parent
REPO_ROOT = ROOT.parent.parent
PROJECT = "temporalns-cloud-run"
WORKER_POOL = "gcp:cloudrunv2/workerPool:WorkerPool"
VERSION = "temporalns:index/workerDeploymentVersion:WorkerDeploymentVersion"
CURRENT = "temporalns:index/workerDeploymentCurrent:WorkerDeploymentCurrent"
REMOVALS = ("delete", "replace", "create-replacement", "delete-replaced")


def load_terraform_rollout():
    """Load the Terraform demo's rollout.py, whose image lookup and Temporal commands work for either stack."""
    spec = importlib.util.spec_from_file_location("terraform_rollout", REPO_ROOT / "terraform/cloud-run/rollout.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    module.deployed_names = deployed_names
    return module


def pulumi(*arguments):
    completed = subprocess.run(("pulumi", *arguments, "--non-interactive"), cwd=ROOT, text=True,
                               stdin=subprocess.DEVNULL, capture_output=True)
    if completed.returncode:
        raise SystemExit(f"pulumi {' '.join(arguments[:2])} failed:\n{error_text(completed)}")
    return completed.stdout


def error_text(completed):
    """Return a failed command's errors, which a JSON preview reports on stdout as diagnostics."""
    try:
        diagnostics = json.loads(completed.stdout).get("diagnostics", [])
    except ValueError:
        diagnostics = []
    errors = [diagnostic["message"].strip() for diagnostic in diagnostics if diagnostic.get("severity") == "error"]
    return "\n".join(errors) or completed.stderr.strip() or completed.stdout.strip()


def deployed_names():
    outputs = json.loads(pulumi("stack", "output", "--json"))
    if "schedule_id" not in outputs:
        raise SystemExit("The Pulumi stack has no deployed demo. Start at step 1 in README.md.")
    return outputs["deployment_name"], outputs["schedule_id"]


def release_settings():
    """Return the recorded image digests by Build ID, and the Build ID selected as Current."""
    config = json.loads(pulumi("config", "--json"))
    try:
        images, current = (config[f"{PROJECT}:{key}"]["value"] for key in ("workerImages", "currentBuildId"))
    except KeyError as missing:
        raise SystemExit(f"Set {missing} in the stack config. Pulumi.example.yaml shows every setting.") from None
    return json.loads(images), current


def registered_builds():
    resources = json.loads(pulumi("stack", "export"))["deployment"].get("resources") or []
    return {resource["inputs"]["buildId"] for resource in resources if resource["type"] == VERSION}


def publish(build_id, message):
    """Build and push the Worker image, unless the Build ID is already published."""
    images, _ = release_settings()
    repository = next(iter(images.values())).split("@", 1)[0]
    image = shared.published_image(repository, build_id)
    if image:
        print(f"{build_id} is already published as {shared.short_digest(image)}. Nothing to build.")
        return
    worker = REPO_ROOT / "worker"
    command = ("docker", "buildx", "build", "--platform", "linux/amd64", "--push",
               "--build-arg", f"RELEASE_MESSAGE={message}",
               "-f", str(worker / "Dockerfile.cloud-run"), "-t", f"{repository}:{build_id}", str(worker))
    print(shlex.join(command), flush=True)
    if subprocess.run(command, stdin=subprocess.DEVNULL).returncode:
        raise SystemExit(f"The {build_id} image wasn't published.")


def stage(build_id, only):
    """Record a Build ID's image digest in the stack config and select it as Current."""
    images, previous_build_id = release_settings()
    published = shared.published_image(next(iter(images.values())).split("@", 1)[0], build_id)
    if not published:
        raise SystemExit(f"{build_id} isn't published yet. Publish it first.")
    image = images.get(build_id, "")
    if not shared.IMAGE_DIGEST.fullmatch(image):
        image = published
    elif image != published:
        print(f"Note: the {build_id} tag in Artifact Registry now points at {shared.short_digest(published)}.\n"
              f"      {build_id} stays on the recorded image. Publish a new Build ID to ship a different one.")

    if only:
        others = registered_builds() - {build_id}
        if others:
            raise SystemExit(f"Pulumi still manages {', '.join(sorted(others))}. Tear the demo down before starting over.")
        images = {build_id: image}
    else:
        images[build_id] = image
    pulumi("config", "set-all", "--plaintext", f"workerImages={json.dumps(images)}",
           "--plaintext", f"currentBuildId={build_id}")

    for name, digest in images.items():
        print(f"  {name:<10} {shared.short_digest(digest)}")
    print(f"  currentBuildId: {previous_build_id} -> {build_id}")


def container_image(state):
    return state["inputs"]["template"]["containers"][0]["image"]


def summarize_preview(steps, registered):
    """Print what a preview does. Return the reasons not to deploy it."""
    problems, touched = [], set()
    counts = {"create": 0, "update": 0, "delete": 0}
    for step in steps:
        operation = "delete" if step["op"] in REMOVALS else step["op"]
        _, _, resource_type, name = step["urn"].split("::", 3)
        if resource_type.startswith("pulumi:") or operation not in counts:
            continue
        label = f"{resource_type.rsplit(':', 1)[-1]} {name}"
        counts[operation] += 1
        if operation == "delete":
            problems.append(f"{label} would be deleted or replaced.")
        if resource_type == WORKER_POOL and operation == "update" and \
                container_image(step["oldState"]) != container_image(step["newState"]):
            problems.append(f"{label} would switch to a different image. A Build ID keeps one image.")
        if resource_type == VERSION:
            touched.add((step.get("newState") or step["oldState"])["inputs"]["buildId"])
        if resource_type == CURRENT and operation != "delete":
            before = step["oldState"]["inputs"]["buildId"] if operation == "update" else "none"
            print(f"  route   Current: {before} -> {step['newState']['inputs']['buildId']}")
        else:
            print(f"  {operation:<7} {label}")
    for build_id in sorted(registered - touched):
        print(f"  keep    WorkerDeploymentVersion worker-{build_id}")
    print(f"  {counts['create']} to create, {counts['update']} to update, {counts['delete']} to delete")
    if not any(counts.values()):
        problems.append("The preview changes nothing. Stage the new Build ID, then check again.")
    return problems


def check_preview():
    """Preview the stack. Reject a preview that changes nothing, deletes anything, or edits a deployed build's image."""
    preview = json.loads(pulumi("preview", "--json"))
    problems = summarize_preview(preview["steps"], registered_builds())
    if problems:
        raise SystemExit("Don't deploy this.\n  " + "\n  ".join(problems))
    print("Ready to deploy with pulumi up.")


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
    commands.add_parser("check-preview", help="preview the stack and reject an empty or destructive change")
    for name, seconds, description in (
        ("wait-run", 300, "wait for a scheduled Workflow to complete on a build"),
        ("wait-drained", 1200, "wait for an earlier build to drain"),
    ):
        wait_parser = commands.add_parser(name, help=description)
        wait_parser.add_argument("build_id")
        wait_parser.add_argument("--timeout", type=int, default=seconds, metavar="SECONDS")
    arguments = parser.parse_args()

    if not os.environ.get("TEMPORAL_ADDRESS"):
        raise SystemExit("This terminal isn't set up. Run: source env.sh")
    if arguments.command == "status":
        shared.status()
    elif arguments.command == "publish":
        publish(arguments.build_id, arguments.message)
    elif arguments.command == "stage":
        stage(arguments.build_id, arguments.only)
    elif arguments.command == "check-preview":
        check_preview()
    elif arguments.command == "wait-run":
        shared.wait_run(arguments.build_id, arguments.timeout)
    else:
        shared.wait_drained(arguments.build_id, arguments.timeout)


shared = load_terraform_rollout()

if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        raise SystemExit("\nStopped watching. Nothing was changed.") from None
