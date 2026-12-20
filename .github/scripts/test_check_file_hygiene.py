import io
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

import check_file_hygiene


def oversized(rel_path: str, root: Path) -> None:
    path = root / rel_path
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(b"x" * (check_file_hygiene.MAX_FILE_SIZE_KB * 1024 + 1))


class LargeFileTests(unittest.TestCase):
    def setUp(self) -> None:
        self._root = check_file_hygiene.ROOT
        self._exit_code = check_file_hygiene.EXIT_CODE
        self._violations = list(check_file_hygiene.VIOLATIONS)
        check_file_hygiene.EXIT_CODE = 0
        check_file_hygiene.VIOLATIONS.clear()

    def tearDown(self) -> None:
        check_file_hygiene.ROOT = self._root
        check_file_hygiene.EXIT_CODE = self._exit_code
        check_file_hygiene.VIOLATIONS[:] = self._violations

    def test_translation_catalogue_size_is_only_a_warning(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            check_file_hygiene.ROOT = Path(tmp)
            rel_path = "shell/translations/caelestia_xx.ts"
            oversized(rel_path, Path(tmp))

            output = io.StringIO()
            with redirect_stdout(output):
                check_file_hygiene.check_large_files([rel_path])

        self.assertIn("Large translation catalogue", output.getvalue())
        self.assertEqual([], check_file_hygiene.VIOLATIONS)
        self.assertEqual(0, check_file_hygiene.EXIT_CODE)

    def test_other_oversized_file_is_an_error(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            check_file_hygiene.ROOT = Path(tmp)
            rel_path = "docs/large.txt"
            oversized(rel_path, Path(tmp))

            output = io.StringIO()
            with redirect_stdout(output):
                check_file_hygiene.check_large_files([rel_path])

        self.assertIn("File too large", output.getvalue())
        self.assertEqual(1, len(check_file_hygiene.VIOLATIONS))
        self.assertEqual(1, check_file_hygiene.EXIT_CODE)


if __name__ == "__main__":
    unittest.main()
