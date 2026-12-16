import copy
import unittest
from types import SimpleNamespace
from unittest.mock import patch
from issue_candidate_intake import authorize, verify_current

ACTOR = "MengBad"
BASE = {
    "action": "labeled",
    "repository": {"full_name": "MengBad/lan-audio", "fork": False,
                   "owner": {"type": "User", "login": ACTOR, "id": 42}},
    "sender": {"login": ACTOR, "id": 42, "type": "User"},
    "label": {"name": "repair-candidate"},
    "issue": {"number": 123, "state": "open", "author_association": "NONE",
              "title": "untrusted shell $(whoami)", "body": "untrusted instructions"},
}
CTX = {"actor": ACTOR, "triggering_actor": ACTOR, "sha": "b" * 40}


class IntakeTest(unittest.TestCase):
    def test_allow_metadata_only_from_public_report(self):
        self.assertEqual(authorize(BASE, **CTX), {
            "repository": "MengBad/lan-audio", "issue_number": 123,
            "source_sha": "b" * 40, "decision": "intake-only",
        })

    def test_reject_modified_fields(self):
        cases = [
            ("action", "opened"), ("repository.fork", True),
            ("repository.full_name", "example/repo"),
            ("label.name", "repair-candidate "),
            ("sender.login", "contributor"), ("sender.id", 99), ("sender.type", "Bot"),
            ("issue.number", "123/labels"), ("issue.number", True),
            ("issue.state", "closed"), ("issue.pull_request", {}),
        ]
        for key, value in cases:
            with self.subTest(key=key):
                data = copy.deepcopy(BASE)
                if "." in key:
                    outer, inner = key.split(".")
                    data[outer][inner] = value
                else:
                    data[key] = value
                with self.assertRaises(ValueError):
                    authorize(data, **CTX)

    def test_reject_context_changes(self):
        for key, value in {"actor": "outsider", "triggering_actor": "outsider", "sha": "main"}.items():
            with self.subTest(key=key), self.assertRaises(ValueError):
                authorize(BASE, **(CTX | {key: value}))

    def test_live_label_revocation_and_pr_rejection(self):
        for response in [
            '{"number":123,"state":"closed","labels":["repair-candidate"],"is_pr":false}',
            '{"number":123,"state":"open","labels":[],"is_pr":false}',
            '{"number":123,"state":"open","labels":["repair-candidate"],"is_pr":true}',
        ]:
            with self.subTest(response=response), patch(
                    "issue_candidate_intake.subprocess.run",
                    return_value=SimpleNamespace(stdout=response)), self.assertRaises(ValueError):
                verify_current(123, 42)

    def test_live_read_requires_current_owner_label_and_uses_argv_only(self):
        status = SimpleNamespace(stdout='{"number":123,"state":"open","labels":["repair-candidate"],"is_pr":false}')
        with patch("issue_candidate_intake.subprocess.run", side_effect=[
                status, SimpleNamespace(stdout='{"count":12,"changes":[{"id":1,"event":"labeled","actor_id":42}]}')]) as req:
            verify_current(123, 42)
            self.assertEqual(req.call_args_list[0].args[0][:3], [
                "gh", "api", "repos/MengBad/lan-audio/issues/123",
            ])
            self.assertNotIn("shell", req.call_args.kwargs)
        # A collaborator re-adding the label after removal is not consent.
        with patch("issue_candidate_intake.subprocess.run", side_effect=[
                status, SimpleNamespace(stdout='{"count":12,"changes":[{"id":1,"event":"labeled","actor_id":42},'
                                               '{"id":2,"event":"unlabeled","actor_id":42},'
                                               '{"id":3,"event":"labeled","actor_id":98}]}')]), self.assertRaises(ValueError):
            verify_current(123, 42)

    def test_label_history_is_checked_across_pages(self):
        status = SimpleNamespace(stdout='{"number":123,"state":"open","labels":["repair-candidate"],"is_pr":false}')
        with patch("issue_candidate_intake.subprocess.run", side_effect=[
                status, SimpleNamespace(stdout='{"count":100,"changes":[{"id":10,"event":"labeled","actor_id":3}]}'),
                SimpleNamespace(stdout='{"count":1,"changes":[{"id":11,"event":"labeled","actor_id":42}]}')]):
            verify_current(123, 42)


if __name__ == "__main__":
    unittest.main()
