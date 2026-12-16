"""Check the real source-export command against synthetic public/private files."""
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import unittest
import zipfile


def clean_env(**extra):
    """The caller's environment without git's own variables, so a GIT_DIR exported in the shell cannot point these commands at a real repository."""
    return {**{key: value for key, value in os.environ.items() if not key.startswith("GIT_")}, **extra}


class SourceArchiveTests(unittest.TestCase):
    def test_private_notes_stay_local_and_public_source_still_ships(self):
        repository = pathlib.Path(__file__).resolve().parents[1]
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory) / "fixture"
            (root / "script").mkdir(parents=True)
            shutil.copyfile(repository / "script/package_source.py", root / "script/package_source.py")
            private = [
                "THINGS_TO_DO_LEDGER.md", "nested/Mixed_Ledger.md", "AGENTS.md", "nested/AGENT.md", "nested/claude.md",
                "GEMINI.md", ".github/copilot-instructions.md",
                ".claude/session.json", ".codex/environments/environment.toml", ".agents/handoff.md",
                "ALPHA_AUDIT_REPORT.md", "ALPHA_IMPLEMENTATION_LEDGER.md", "ALPHA_PR_DESCRIPTION.md", ".env",
                # Personal cat data: the private folder, saved plans, and the Mac app's backup and recovery files.
                "private/my-household.plan.json", "nested/luna.plan.json", "plan.json",
                "nested/plan-backup-1797346127-7244956E.json", "plan-recovery-1797346127-7244956E.json", "purrtion-plan.json",
            ]
            public = [
                "LICENSE", "docs/ENGINE.md", "ALPHA_KNOWN_ISSUES.md", ".env.example",
                ".github/workflows/ci.yml", "tests/browser_smoke.py", "apps/web/index.ts",
            ]
            for name in private + public:
                path = root / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text("Synthetic source-export fixture\n")
            outside = pathlib.Path(directory) / "outside.txt"
            outside.write_text("Do not follow this link\n")
            (root / "linked.txt").symlink_to(outside)
            output = pathlib.Path(directory) / "source.zip"
            subprocess.run([sys.executable, str(root / "script/package_source.py"), str(output)],
                           check=True, capture_output=True, text=True, env=clean_env())
            with zipfile.ZipFile(output) as archive:
                names = set(archive.namelist())
            prefix = "purrtion/"
            for name in private + ["linked.txt"]:
                self.assertNotIn(prefix + name, names, name)
            for name in public:
                self.assertIn(prefix + name, names, name)

    def test_in_a_git_checkout_only_tracked_files_ship(self):
        repository = pathlib.Path(__file__).resolve().parents[1]
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory) / "fixture"
            (root / "script").mkdir(parents=True)
            shutil.copyfile(repository / "script/package_source.py", root / "script/package_source.py")
            # Names that no exclusion pattern knows: an exported plan saved under the cat's name, and a notes file.
            untracked = ["Luna.json", "notes/luna-weights.csv"]
            tracked = ["README.md", "docs/ENGINE.md", "script/package_source.py"]
            for name in untracked + tracked[:2]:
                path = root / name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text("Synthetic source-export fixture\n")
            git = ["git", "-C", str(root)]
            subprocess.run([*git, "init", "--quiet"], check=True, capture_output=True, text=True, env=clean_env())
            subprocess.run([*git, "add", "--", *tracked], check=True, capture_output=True, text=True, env=clean_env())
            output = pathlib.Path(directory) / "source.zip"
            subprocess.run([sys.executable, str(root / "script/package_source.py"), str(output)],
                           check=True, capture_output=True, text=True, env=clean_env())
            with zipfile.ZipFile(output) as archive:
                names = set(archive.namelist())
            self.assertEqual(names, {"purrtion/" + name for name in tracked})

    def test_a_work_tree_whose_repository_lies_elsewhere_is_a_checkout_too(self):
        # GIT_DIR and GIT_WORK_TREE: the work tree has no `.git` entry, and untracked files must stay out all the same.
        repository = pathlib.Path(__file__).resolve().parents[1]
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory) / "fixture"
            (root / "script").mkdir(parents=True)
            shutil.copyfile(repository / "script/package_source.py", root / "script/package_source.py")
            tracked = ["README.md", "script/package_source.py"]
            for name in ["Luna.json", "README.md"]:
                (root / name).write_text("Synthetic source-export fixture\n")
            env = clean_env(GIT_DIR=str(pathlib.Path(directory) / "elsewhere.git"), GIT_WORK_TREE=str(root))
            subprocess.run(["git", "init", "--quiet"], check=True, capture_output=True, text=True, env=env, cwd=root)
            subprocess.run(["git", "add", "--", *tracked], check=True, capture_output=True, text=True, env=env, cwd=root)
            self.assertFalse((root / ".git").exists())
            output = pathlib.Path(directory) / "source.zip"
            subprocess.run([sys.executable, str(root / "script/package_source.py"), str(output)],
                           check=True, capture_output=True, text=True, env=env)
            with zipfile.ZipFile(output) as archive:
                names = set(archive.namelist())
            self.assertEqual(names, {"purrtion/" + name for name in tracked})


    def test_a_folder_inside_another_work_tree_is_refused(self):
        # A copy of the source with no repository of its own, inside some other repository: git answers for the outer one, where
        # these files are untracked. Packaging everything would ship private files; packaging the outer list would ship nothing.
        repository = pathlib.Path(__file__).resolve().parents[1]
        with tempfile.TemporaryDirectory() as directory:
            outer = pathlib.Path(directory) / "outer"
            root = outer / "nested" / "fixture"
            (root / "script").mkdir(parents=True)
            shutil.copyfile(repository / "script/package_source.py", root / "script/package_source.py")
            for name in ["Luna.json", "README.md"]:
                (root / name).write_text("Synthetic source-export fixture\n")
            subprocess.run(["git", "-C", str(outer), "init", "--quiet"], check=True, capture_output=True, text=True, env=clean_env())
            output = pathlib.Path(directory) / "source.zip"
            run = subprocess.run([sys.executable, str(root / "script/package_source.py"), str(output)],
                                 capture_output=True, text=True, env=clean_env())
            self.assertNotEqual(run.returncode, 0)
            self.assertIn("inside another git work tree", run.stderr)
            self.assertFalse(output.exists())


if __name__ == "__main__":
    unittest.main()
