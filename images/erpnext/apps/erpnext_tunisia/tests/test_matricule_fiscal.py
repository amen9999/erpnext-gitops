import unittest

from erpnext_tunisia.matricule_fiscal import normalize


class TestMatriculeFiscal(unittest.TestCase):
    def test_valid_ids_are_normalized(self):
        for value in ("1234567A/A/M/000", "1234567aam000", " 1234567 A / A / M / 000 ", "1234567-A-A-M-000"):
            with self.subTest(value):
                self.assertEqual(normalize(value), "1234567A/A/M/000")

    def test_short_form(self):
        self.assertEqual(normalize("1234567a"), "1234567A")

    def test_invalid_ids(self):
        for value in ("", "123456A/A/M/000", "1234567O/A/M/000", "1234567A/Z/M/000", "1234567A/A/M/00", "FR12345678901"):
            with self.subTest(value):
                self.assertIsNone(normalize(value))


if __name__ == "__main__":
    unittest.main()
