"""Small negative controls for the replay verifier."""
import unittest

from verify import POLICIES, compare


class ReplayTests(unittest.TestCase):
    def setUp(self):
        self.rows = [dict(group="standard", seed="1", algorithm=p, hash="A", misses="0")
                     for p in POLICIES]

    def test_order_is_irrelevant(self):
        self.assertEqual(len(compare(self.rows, reversed(self.rows))), 3)

    def test_rejects_invalid_evidence(self):
        a, b, c = self.rows
        for reason, rows in [
            ("missing", [a, b]),
            ("duplicate", [a, b, b]),
            ("unpaired", [a, b, dict(c, hash="B")]),
            ("different value", [a, b, dict(c, misses=1)]),
            ("extra field", [a, b, dict(c, extra="")]),
            ("different seed", [dict(row, seed="2") for row in self.rows]),
        ]:
            with self.subTest(reason=reason), self.assertRaises(ValueError):
                compare(self.rows, rows)


if __name__ == "__main__":
    unittest.main()
