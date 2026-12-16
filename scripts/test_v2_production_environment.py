"""Production protection fixtures; no network calls and no deployment changes."""

import unittest

from assert_v2_production_environment import assert_v2_production_environment


class ProductionEnvironmentTest(unittest.TestCase):
    def setUp(self):
        self.ref = "refs/heads/main"
        self.env = {
            "name": "v2-production",
            "protection_rules": [
                {"type": "required_reviewers", "reviewers": [{"type": "User", "reviewer": {"id": 17}}]}
            ],
            "deployment_branch_policy": {
                "protected_branches": False,
                "custom_branch_policies": True,
            },
        }
        self.policies = {
            "total_count": 1,
            "branch_policies": [{"name": "main", "type": "branch"}],
        }

    def validate(self):
        assert_v2_production_environment(self.ref, self.env, self.policies)

    def test_approved_expected_production_policy(self):
        self.validate()

    def test_default_environment_with_no_protection(self):
        self.env = {"name": "v2-production", "protection_rules": [], "deployment_branch_policy": None}
        with self.assertRaisesRegex(ValueError, "deployment reviewer"):
            self.validate()

    def test_absent_environment(self):
        self.env = {}
        with self.assertRaisesRegex(ValueError, "Configure"):
            self.validate()

    def test_wait_timer_is_not_a_review(self):
        self.env["protection_rules"] = [{"type": "wait_timer", "wait_timer": 10}]
        with self.assertRaisesRegex(ValueError, "deployment reviewer"):
            self.validate()

    def test_empty_reviewer_list_is_not_a_review(self):
        self.env["protection_rules"][0]["reviewers"] = []
        with self.assertRaisesRegex(ValueError, "deployment reviewer"):
            self.validate()

    def test_tag_is_not_a_main_branch_rule(self):
        self.policies["branch_policies"][0]["type"] = "tag"
        with self.assertRaisesRegex(ValueError, "exactly the branch main"):
            self.validate()

    def test_missing_policy_type_is_not_proof(self):
        self.policies["branch_policies"][0].pop("type")
        with self.assertRaisesRegex(ValueError, "exactly the branch main"):
            self.validate()

    def test_additional_policy_is_not_main_only(self):
        self.policies["total_count"] += 1
        self.policies["branch_policies"].append({"name": "release/*", "type": "branch"})
        with self.assertRaisesRegex(ValueError, "exactly the branch main"):
            self.validate()

    def test_wildcard_is_not_main_only(self):
        self.policies["branch_policies"][0]["name"] = "ma*"
        with self.assertRaisesRegex(ValueError, "exactly the branch main"):
            self.validate()

    def test_non_main_dispatch_ref_rejected(self):
        for ref in ("refs/tags/main", "refs/heads/v2/formal-asset-check"):
            self.ref = ref
            with self.assertRaisesRegex(ValueError, "must run from the main branch"):
                self.validate()

    def test_general_protected_branches_setting_is_not_main_only(self):
        self.env["deployment_branch_policy"] = {"protected_branches": True, "custom_branch_policies": False}
        with self.assertRaisesRegex(ValueError, "custom main-only"):
            self.validate()


if __name__ == "__main__":
    unittest.main()
