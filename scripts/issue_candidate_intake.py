"""Owner-authorized intake; never reads issue titles, descriptions, or attachments."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys

REPOSITORY = "MengBad/lan-audio"
OWNER = "MengBad"
LABEL = "repair-candidate"


def authorize(event, *, actor, triggering_actor, sha):
    repo = event.get("repository", {})
    sender = event.get("sender", {})
    owner = repo.get("owner", {})
    issue = event.get("issue", {})
    number = issue.get("number")
    if (
        event.get("action") != "labeled"
        or repo.get("full_name") != REPOSITORY
        or repo.get("fork") is not False
        or owner.get("login") != OWNER
        or owner.get("type") != "User"
        or sender.get("type") != "User"
        or sender.get("login") != OWNER
        or actor != OWNER
        or triggering_actor != OWNER
        or not isinstance(owner.get("id"), int)
        or owner.get("id") <= 0
        or sender.get("id") != owner.get("id")
        or event.get("label", {}).get("name") != LABEL
        or issue.get("state") != "open"
        or "pull_request" in issue
        or type(number) is not int
        or number < 1
        or not re.fullmatch(r"[0-9a-f]{40}", sha)
    ):
        raise ValueError("event not authorized")
    return {"repository": REPOSITORY, "issue_number": number,
            "source_sha": sha, "decision": "intake-only"}


def verify_current(number):
    # Only use the platform-generated issue number as a path argument; no shell.
    raw = subprocess.run(
        ["gh", "api", f"repos/{REPOSITORY}/issues/{number}",
         "--jq", '{number, state, labels: [.labels[].name], is_pr: has("pull_request")}'],
        capture_output=True, text=True, check=True, timeout=20,
    )
    current = json.loads(raw.stdout)
    if (current.get("number") != number or current.get("state") != "open"
            or current.get("is_pr") is not False or LABEL not in current.get("labels", [])):
        raise ValueError("current issue lacks live authorization")


def main():
    try:
        event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text())
        candidate = authorize(event, actor=os.environ["GITHUB_ACTOR"],
                              triggering_actor=os.environ["GITHUB_TRIGGERING_ACTOR"],
                              sha=os.environ["GITHUB_SHA"])
        verify_current(candidate["issue_number"])
        Path(sys.argv[1]).write_text(json.dumps(candidate, sort_keys=True) + "\n")
    except (ValueError, OSError, KeyError, subprocess.SubprocessError):
        sys.exit("No candidate emitted: authorization could not be verified.")
    print(f"Authorized intake only for issue #{candidate['issue_number']}")


if __name__ == "__main__":
    main()
