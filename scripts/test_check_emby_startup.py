import unittest

from check_emby_startup import check_startup


class StartupTest(unittest.TestCase):
    def setUp(self):
        self.log = []
        for n, resume in enumerate([False, True, True, False], 1):
            saved = 90000 if resume else 0
            actual = 85000 if resume else 100
            self.log.extend([
                f"U94 begin={n} resume={str(resume).lower()}",
                "U94 clickUs=100000", "U94 windowUs=101000",
                f"U94 round={n} savedMs={saved} resumedMs={actual}",
                "U94 pullUs=105000", f"U94 checkpointMs={saved + 6000}",
            ])
        self.log.append("U94 passed")

    def test_four_rounds(self):
        result = check_startup(self.log)
        self.assertEqual([r["resume"] for r in result], [False, True, True, False])
        self.assertEqual(result[0]["firstPullMs"], 5)

    def test_incomplete_or_mixed_measurements_fail(self):
        for index, replacement in [
            (0, "U94 begin=1 resume=true"), (4, "U94 pullUs=90"),
            (4, "U94 unrelated"), (5, "U94 checkpointMs=10"),
            (9, "U94 round=2 savedMs=90000 resumedMs=90000"),
            (15, "U94 round=3 savedMs=91000 resumedMs=86000"),
            (-1, "U94 openFailed=4"),
        ]:
            with self.subTest(index=index), self.assertRaises(ValueError):
                check_startup(self.log[:index] + [replacement] + self.log[index+1:] if index >= 0
                              else self.log[:-1] + [replacement])
        with self.assertRaises(ValueError):
            check_startup(self.log[:4] + [self.log[4]] + self.log[4:])
