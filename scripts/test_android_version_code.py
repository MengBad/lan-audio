import unittest

from android_version_code import MAX_VERSION_CODE, android_split_version_code, android_version_code


class AndroidVersionCodeTest(unittest.TestCase):
    def test_legacy_build_formula_and_immutable_version(self):
        self.assertEqual(android_version_code("1.23"), 3_230)
        self.assertEqual(android_version_code("1.23.1"), 3_231)
        self.assertEqual(android_version_code("2.0"), 4_000)
        self.assertEqual(android_version_code("2.0.0"), 4_000)

    def test_first_correction_clears_published_rc_and_v1_codes(self):
        self.assertEqual(android_version_code("2.0.1"), 8_001)
        self.assertEqual(android_split_version_code(android_version_code("1.23"), "x86_64"), 7_230)
        self.assertEqual(android_split_version_code(android_version_code("2.0.0"), "x86_64"), 8_000)
        base = android_version_code("2.0.1")
        self.assertEqual(android_split_version_code(base, "armeabi-v7a"), 9_001)
        self.assertEqual(android_split_version_code(base, "arm64-v8a"), 10_001)
        self.assertEqual(android_split_version_code(base, "x86_64"), 12_001)

    def test_split_range_and_abi_are_validated(self):
        self.assertEqual(android_split_version_code(MAX_VERSION_CODE - 4_000, "x86_64"), MAX_VERSION_CODE)
        for base, abi in ((0, "x86_64"), (MAX_VERSION_CODE, "x86_64"), (123, "unknown")):
            with self.subTest(base=base, abi=abi), self.assertRaises(ValueError):
                android_split_version_code(base, abi)

    def test_patch_minor_and_major_rollovers_are_strict(self):
        versions = ["2.0.1", "2.0.2", "2.0.9999", "2.1.0", "2.999.9999", "3.0.0"]
        codes = list(map(android_version_code, versions))
        self.assertEqual(codes, sorted(set(codes)))

    def test_digit_overlap_and_bad_versions_are_rejected(self):
        for version in ("2.0.10000", "2.1000.0", "2.01.1", "2..1", "-2.0.1", "2.0.1-rc.1"):
            with self.subTest(version=version), self.assertRaises(ValueError):
                android_version_code(version)

    def test_play_bound_is_inclusive(self):
        self.assertEqual(android_version_code("211.999.2000"), MAX_VERSION_CODE)
        with self.assertRaises(ValueError):
            android_version_code("211.999.2001")


if __name__ == "__main__":
    unittest.main()
